// #155 Firestore 쓰기 예산(#153) 확인 + R12(광고 2배·부스터 판 정산 1회) — 목 브리지 + 헤드리스 Chrome.
// 구매 1회·판 시작·판 정산마다 cloudSave 호출 수를 센다. 다른 버전과 비교하려면 html 경로를 넘긴다.
//   cd tool/webtest && node write_budget.mjs [index.html 경로]
// 원본 index.html은 건드리지 않고 mock_bridge.html을 주입한 사본을 임시 폴더에서 서빙한다.
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const src = path.resolve(process.argv[2] || path.join(www, 'index.html'));
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-budget-'));
const html = fs.readFileSync(src, 'utf8');
fs.writeFileSync(path.join(root, 'index.html'), html.replace('<head>', '<head>' + fs.readFileSync(path.join(here, 'mock_bridge.html'), 'utf8')));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(8091);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
const errors = []; page.on('pageerror', e => errors.push(e.message));
const wait = ms => page.waitForTimeout(ms);
const saves = () => page.evaluate(() => window.__calls.filter(c => c[0] === 'cloudSave').length);
const reset = () => page.evaluate(() => { window.__calls.length = 0; });
console.log('대상:', src);
await page.goto('http://localhost:8091/index.html'); await wait(1800);
if (await page.isVisible('#nickmodal')) { await page.click('#nickSkip'); await wait(150); }
ok(await page.evaluate(() => _cloudReady), 'startup sync finished (_cloudReady)');

// 준비: 코인 3,000 + 부스터 3판 지급 후 디바운스가 끝날 때까지 대기
await page.evaluate(() => { addCoins(3000);
  if (typeof addItem === 'function') addItem('booster', 3); else SAVE.boosterRuns += 3; save(); });
await wait(2900); await reset();

const table = [];
async function measure(label, fn) {
  await reset(); await page.evaluate(fn); await wait(150);
  const now = await saves(); await wait(2900); const total = await saves();
  table.push({ label, immediate: now, total }); console.log(`  ${label}: 즉시 ${now}회, 3초 안 합계 ${total}회`);
  return { now, total };
}
let m = await measure('소모품 구매(부활권)', () => onBuyItem(CONSUMABLES.find(c => c.id === 'revive')));
const itemBuy = m;
m = await measure('스킨 구매(aqua)', () => onSkinTap(SKINS.find(s => s.id === 'aqua')));
const skinBuy = m;
m = await measure('연속 구매 3회(1초 안)', () => { const it = CONSUMABLES.find(c => c.id === 'shield'); onBuyItem(it); onBuyItem(it); onBuyItem(it); });
const burst = m;
m = await measure('판 시작(부스터 적용)', () => startGame());
ok(m.total === 1, 'run start with booster = 1 debounced write');
ok(await page.evaluate(() => runBooster === true), 'booster applied to this run');

// R12: 판 정산 — 광고 2배(콜백이 하는 일과 같게 coinMult=2) + 부스터, 이후 pagehide로 다시 정산 시도
const r12 = await page.evaluate(() => {
  const dev = deviceId(); const before = SAVE.coinLedger.earned[dev] || 0;
  score = 50; gameOver(); coinMult = 2; const expected = earnedCoins(2);
  window.__calls.length = 0;
  commitRun(); window.dispatchEvent(new Event('pagehide')); commitRun();
  return { expected, delta: (SAVE.coinLedger.earned[dev] || 0) - before, booster: runBooster };
});
await wait(150); const endNow = await saves(); await wait(2900); const endTotal = await saves();
table.push({ label: '판 정산(2배+부스터, pagehide 재시도 포함)', immediate: endNow, total: endTotal });
console.log(`  판 정산: 즉시 ${endNow}회, 3초 안 합계 ${endTotal}회 / 지급 ${r12.delta} (기대 ${r12.expected})`);
ok(r12.booster && r12.expected > 0 && r12.delta === r12.expected, 'R12 ad-double + booster coins recorded exactly once');
ok(endTotal === 1, 'run end = 1 debounced write');

// #155 기준: 구매는 즉시 쓰기 없이 디바운스 1회
ok(itemBuy.now === 0 && itemBuy.total === 1, 'item purchase: no immediate write, 1 debounced write');
ok(skinBuy.now === 0 && skinBuy.total === 1, 'skin purchase: no immediate write, 1 debounced write');
ok(burst.total === 1, 'burst of 3 purchases = 1 debounced write');
ok(errors.length === 0, 'no JS errors: ' + JSON.stringify(errors));
await browser.close(); server.close(); fs.rmSync(root, { recursive: true, force: true });
console.log(fails.length ? '\nFAILED: ' + fails.length : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
