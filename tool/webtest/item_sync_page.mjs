// #157 소모품 원장 — 실제 페이지(헤드리스 Chrome + 목 브리지)에서 클라우드 동기화 경로(cloudResync → mergeCloud)를 확인한다.
// 클라우드(목 브리지 __cloud.A)는 새로고침해도 처음 값으로 돌아가므로 "클라우드에 반영되기 전 사용 → 재실행 → 옛 클라우드 병합"을
// 그대로 재현한다. 원본 index.html은 건드리지 않고 mock_bridge.html을 주입한 사본을 임시 폴더에서 서빙한다.
//   cd tool/webtest && node item_sync_page.mjs [index.html 경로]
// 종료 코드: 모두 통과 0, 하나라도 실패 1.
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const src = path.resolve(process.argv[2] || path.join(www, 'index.html'));
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-item-sync-'));
// 목 브리지 뒤에 시드 스크립트: sessionStorage에 적어 둔 클라우드 문서를 uid A의 클라우드로 쓴다(새로고침해도 같은 옛 값).
const seed = '<script>try { const c = sessionStorage.getItem("seedCloud"); if (c) window.__cloud.A = JSON.parse(c); } catch (e) {}</script>';
fs.writeFileSync(path.join(root, 'index.html'), fs.readFileSync(src, 'utf8')
  .replace('<head>', '<head>' + fs.readFileSync(path.join(here, 'mock_bridge.html'), 'utf8') + seed));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const PORT = 8093;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const errors = [];
const wait = (p, ms) => p.waitForTimeout(ms);
const S = p => p.evaluate(() => ({ revive: SAVE.items.revive, shield: SAVE.items.shield, booster: SAVE.boosterRuns }));
const fmt = o => JSON.stringify(o);

// 다른 기기(dOther)에서 산 소모품이 이미 클라우드에 있는 문서(원장 있음). 코인 원장은 비워 둔다.
const LEDGER_CLOUD = { nickname: 'Tester', nickSet: true, best: 5, coins: 0, coinLedger: { earned: {}, spent: {} },
  itemLedger: { revive: { earned: { dOther: 2 }, spent: {} }, shield: { earned: { dOther: 1 }, spent: {} },
                booster: { earned: { dOther: 3 }, spent: {} } },
  items: { revive: 2, shield: 1, booster: 0 }, boosterRuns: 3 };
// 원장이 없던 구 버전 앱이 올린 문서
const OLD_CLOUD = { nickname: 'Tester', nickSet: true, best: 5, coins: 0, items: { revive: 2, shield: 1, booster: 0 }, boosterRuns: 3 };

async function openCtx(cloud) {
  const ctx = await browser.newContext({ viewport: { width: 360, height: 800 } });
  await ctx.addInitScript(c => {
    if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    sessionStorage.setItem('seedCloud', c);
    localStorage.setItem('bt_save_v2', JSON.stringify({ nickSet: true, nickname: 'Tester' }));
  }, JSON.stringify(cloud));
  const page = await ctx.newPage();
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error' && !(m.location().url || '').endsWith('/favicon.ico')) errors.push(m.text()); });
  await page.goto(`http://localhost:${PORT}/index.html`); await wait(page, 1800);
  return { ctx, page };
}
// 백업(디바운스 2.5초)이 나가기 전에 종료 → 재실행. 목 클라우드는 처음 값(옛 문서)으로 돌아간다.
async function restart(page) {
  await page.evaluate(() => { if (_cloudTimer) clearTimeout(_cloudTimer); });
  await page.reload(); await wait(page, 1800);
}

// ── 1) N3: 원장 있는 클라우드 — 부활권·보호막·부스터 사용 → 백업 전 종료 → 재실행(cloudResync) ──
{ const { ctx, page } = await openCtx(LEDGER_CLOUD);
  ok(await page.evaluate(() => _cloudReady && _cloudOn), '시작 동기화 완료(_cloudReady·_cloudOn)');
  let s = await S(page); ok(fmt(s) === fmt({ revive: 2, shield: 1, booster: 3 }), '클라우드 병합 → 부활 2·보호막 1·부스터 3판: ' + fmt(s));
  // 판 시작(부스터 1판 차감) → 게임 오버 → 부활권 버튼 클릭 → 보호막은 첫 피격 경로와 같은 useItem 호출
  await page.evaluate(() => { showScreen(null); startGame(); }); await wait(page, 300);
  await page.evaluate(() => gameOver()); await wait(page, 900);
  const btn = await page.textContent('#reviveItemBtn');
  ok(await page.isVisible('#reviveItemBtn') && btn.includes('(2)'), '게임 오버 부활권 버튼 (2): ' + btn.trim());
  await page.click('#reviveItemBtn'); await wait(page, 300);
  const usedShield = await page.evaluate(() => useItem('shield'));
  s = await S(page); ok(usedShield && fmt(s) === fmt({ revive: 1, shield: 0, booster: 2 }), '사용 후 → 부활 1·보호막 0·부스터 2판: ' + fmt(s));
  await page.evaluate(() => save());
  await restart(page);
  s = await S(page); ok(fmt(s) === fmt({ revive: 1, shield: 0, booster: 2 }), 'N3 재실행 + 옛 클라우드 병합 → 되살아나지 않음: ' + fmt(s));
  // 반복 병합(같은 옛 클라우드로 cloudResync 3번 더)
  for (let i = 0; i < 3; i++) await page.evaluate(() => cloudResync());
  s = await S(page); ok(fmt(s) === fmt({ revive: 1, shield: 0, booster: 2 }), '같은 옛 클라우드로 cloudResync 3회 더 → 그대로: ' + fmt(s));
  // 화면: 새 판 게임 오버에서 부활권 (1)
  await page.evaluate(() => { showScreen(null); startGame(); }); await wait(page, 300);
  await page.evaluate(() => gameOver()); await wait(page, 900);
  const btn2 = await page.textContent('#reviveItemBtn');
  ok(btn2.includes('(1)'), '재실행 후 게임 오버 부활권 버튼 (1): ' + btn2.trim());
  // 마지막 부활권까지 사용 → 재실행 → 0 유지, 버튼 숨김
  await page.click('#reviveItemBtn'); await wait(page, 300); await page.evaluate(() => save());
  await restart(page);
  s = await S(page);
  await page.evaluate(() => { showScreen(null); startGame(); }); await wait(page, 300);
  await page.evaluate(() => gameOver()); await wait(page, 900);
  ok(s.revive === 0 && !(await page.isVisible('#reviveItemBtn')), '마지막 부활권 사용 → 재실행 후 0, 버튼 숨김: ' + fmt(s));
  await ctx.close(); }

// ── 2) 구 버전 데이터: 원장 없는 클라우드 → 이관 → 사용 → 재실행(같은 옛 문서 병합) ──
{ const { ctx, page } = await openCtx(OLD_CLOUD);
  let s = await S(page); ok(fmt(s) === fmt({ revive: 2, shield: 1, booster: 3 }), '구 버전 클라우드 이관 → 부활 2·보호막 1·부스터 3판: ' + fmt(s));
  const legacy = await page.evaluate(() => ['revive', 'shield', 'booster'].map(k => SAVE.itemLedger[k].earned.legacy));
  ok(fmt(legacy) === '[2,1,3]', 'legacy 키로 이관: ' + fmt(legacy));
  await page.evaluate(() => { useItem('revive'); useItem('shield'); useItem('booster'); save(); });
  await restart(page);
  s = await S(page); ok(fmt(s) === fmt({ revive: 1, shield: 0, booster: 2 }), '사용 → 재실행 + 구 클라우드 다시 병합 → 두 배·복구 없음: ' + fmt(s));
  await ctx.close(); }

// ── 3) 출석 보상(4일차 부스터 +3판, 6일차 보호막 +1)과 소모품 사용 1회의 쓰기 횟수 ──
{ const { ctx, page } = await openCtx(LEDGER_CLOUD);
  const saves = () => page.evaluate(() => window.__calls.filter(c => c[0] === 'cloudSave').length);
  await wait(page, 2900);   // 시작 동기화 푸시 디바운스 끝날 때까지
  const claim = async streak => {
    await page.evaluate(st => { SAVE.daily = { last: yesterdayStr(), streak: st }; renderDaily(); showScreen('daily'); }, streak);
    await wait(page, 200); await page.click('#claimDaily'); await wait(page, 300);
  };
  let before = await S(page); const coins0 = await page.evaluate(() => SAVE.coins);
  await claim(3); let s = await S(page);
  ok(s.booster === before.booster + 3 && s.shield === before.shield && s.revive === before.revive, '출석 4일차 → 부스터 +3판만: ' + fmt(before) + ' → ' + fmt(s));
  before = s; await claim(5); s = await S(page);
  ok(s.shield === before.shield + 1 && s.booster === before.booster && s.revive === before.revive, '출석 6일차 → 보호막 +1만: ' + fmt(before) + ' → ' + fmt(s));
  before = s; await claim(0); s = await S(page); const coins1 = await page.evaluate(() => SAVE.coins);
  ok(fmt(s) === fmt(before) && coins1 > coins0, '출석 1일차(코인 보상) → 소모품 그대로, 코인만 증가: ' + coins0 + ' → ' + coins1);
  await page.evaluate(() => showScreen(null));
  await wait(page, 2900);
  // 소모품 사용 1회(부활권) → 즉시 0회, 디바운스 1회
  await page.evaluate(() => { window.__calls.length = 0; useItem('revive'); save(); });
  await wait(page, 150); const now = await saves(); await wait(page, 2900); const total = await saves();
  ok(now === 0 && total === 1, `소모품 사용 1회 → cloudSave 즉시 ${now}회, 3초 안 합계 ${total}회 (기대 0·1)`);
  const pushed = await page.evaluate(() => { const c = window.__calls.filter(x => x[0] === 'cloudSave').pop(); return c && c[1]; });
  ok(!!(pushed && pushed.itemLedger && pushed.itemLedger.revive.spent[await page.evaluate(() => deviceId())] === 1),
    '푸시된 문서에 이 기기 사용 기록(spent) 포함');
  const bytes = Buffer.byteLength(JSON.stringify(pushed.itemLedger));
  console.log(`  참고: 푸시된 itemLedger 크기 ${bytes}바이트 (기기 2개 키)`);
  await ctx.close(); }

ok(errors.length === 0, '스크립트 예외 0건: ' + fmt(errors));
await browser.close(); server.close(); fs.rmSync(root, { recursive: true, force: true });
console.log(fails.length ? '\nFAILED ' + fails.length : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
