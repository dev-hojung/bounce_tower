// #156 소모품 원장 — 실제 페이지(헤드리스 Chrome) 흐름 검증. 브리지 없는 브라우저 모드(클라우드 없음)로
// 구 버전 저장 데이터를 넣고 상점 표시·부스터 소모·부활권 사용·재실행 유지·출석 4일차 지급을 확인한다.
//   cd tool/webtest && node item_flow.mjs [index.html 경로] [스크린샷 폴더]
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const src = path.resolve(process.argv[2] || path.join(here, '../../assets/www/index.html'));
const www = path.resolve(here, '../../assets/www');
const shots = process.argv[3] || fs.mkdtempSync(path.join(os.tmpdir(), 'bt-item-flow-shots-'));
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-item-flow-'));
fs.writeFileSync(path.join(root, 'index.html'), fs.readFileSync(src, 'utf8'));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(8091);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const ctx = await browser.newContext({ viewport: { width: 360, height: 800 } });
// 구 버전 저장 데이터(원장 없음): 부활권 2, 보호막 1, 부스터 2판, 효과 없던 4일차 부스터 1개
await ctx.addInitScript(() => {
  if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
  localStorage.setItem('bt_save_v2', JSON.stringify({ coins: 300, best: 10, nickSet: true, nickname: 'Tester',
    items: { revive: 2, shield: 1, booster: 1 }, boosterRuns: 2 }));
});
const page = await ctx.newPage();
const errors = []; page.on('pageerror', e => errors.push(e.message));
page.on('console', m => { if (m.type() === 'error' && !(m.location().url || '').endsWith('/favicon.ico')) errors.push(m.text()); });
const S = () => page.evaluate(() => ({ revive: SAVE.items.revive, shield: SAVE.items.shield, booster: SAVE.boosterRuns,
  itemsBooster: SAVE.items.booster, coins: SAVE.coins, hasLedger: !!SAVE.itemLedger }));
await page.goto('http://localhost:8091/index.html'); await page.waitForTimeout(1500);

// 1) 이관 + 상점 아이템 탭 표시
let s = await S();
ok(s.hasLedger && s.revive === 2 && s.shield === 1 && s.booster === 5 && s.itemsBooster === 0 && s.coins === 300,
  '구 버전 데이터 이관 → 부활 2·보호막 1·부스터 5판, 코인 300 그대로: ' + JSON.stringify(s));
await page.evaluate(() => { shopCat = 'item'; renderShop(); showScreen('shop'); });
await page.waitForTimeout(200);
const shopTxt = await page.textContent('#skinGrid');
const have = (shopTxt.match(/(?:Owned|보유)\s*\d+/g) || []).map(x => +x.replace(/\D/g, ''));
ok(JSON.stringify(have) === '[2,5,1]', '상점 아이템 탭 보유 수 표시: ' + shopTxt.replace(/\s+/g, ' '));
await page.screenshot({ path: path.join(shots, '1_shop_items.png') });

// 2) 판 시작 → 부스터 1판 소모·적용 / 보호막 준비
await page.evaluate(() => { showScreen(null); startGame(); });
await page.waitForTimeout(300);
const run = await page.evaluate(() => ({ runBooster, shieldReady, booster: SAVE.boosterRuns }));
ok(run.runBooster === true && run.booster === 4 && run.shieldReady === true, '판 시작: 부스터 5→4·적용, 시작 보호막 준비: ' + JSON.stringify(run));

// 3) 게임 오버 → 부활권 버튼(2) → 사용 → 1
await page.evaluate(() => gameOver()); await page.waitForTimeout(900);
const btn = await page.textContent('#reviveItemBtn');
ok(await page.isVisible('#reviveItemBtn') && btn.includes('(2)'), '게임 오버 부활권 버튼 표시: ' + btn);
await page.screenshot({ path: path.join(shots, '2_gameover_revive.png') });
await page.click('#reviveItemBtn'); await page.waitForTimeout(300);
s = await S(); ok(s.revive === 1, '부활권 사용 → 1개');
await page.evaluate(() => gameOver()); await page.waitForTimeout(900);
ok(!(await page.isVisible('#reviveItemBtn')), '같은 판 두 번째 게임 오버에서는 부활권 버튼 숨김(기존 동작)');

// 4) 재실행(새로고침) 후에도 유지(되살아나지 않음)
await page.evaluate(() => save()); await page.reload(); await page.waitForTimeout(1500);
s = await S(); ok(s.revive === 1 && s.booster === 4 && s.shield === 1, '재실행 후 유지: ' + JSON.stringify(s));

// 5) 출석 4일차(연속 3일 다음) → 부스터 +3판
await page.evaluate(() => { SAVE.daily = { last: yesterdayStr(), streak: 3 }; renderDaily(); showScreen('daily'); });
await page.waitForTimeout(200);
await page.click('#claimDaily'); await page.waitForTimeout(300);
s = await S(); ok(s.booster === 7, '출석 4일차 → 부스터 4→7판: ' + s.booster);
await page.screenshot({ path: path.join(shots, '3_daily_day4.png') });

// 6) 부활권 0개면 게임 오버 버튼 숨김
await page.evaluate(() => { showScreen(null); startGame(); }); await page.waitForTimeout(200);
await page.evaluate(() => { useItem('revive'); gameOver(); }); await page.waitForTimeout(900);
s = await S(); ok(s.revive === 0 && await page.isVisible('#over') && !(await page.isVisible('#reviveItemBtn')), '부활권 0개 → 게임 오버에서 버튼 숨김');

ok(errors.length === 0, '스크립트 예외 0건: ' + JSON.stringify(errors));
console.log('screenshots: ' + shots);
await browser.close(); server.close();
console.log(fails.length ? '\nFAILED ' + fails.length : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
