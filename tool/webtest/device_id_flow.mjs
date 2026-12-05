// #164 기기 ID 유출 검사 — 실제 페이지(헤드리스 Chrome + 목 브리지)에서 load()·save()·cloudSave·mergeCloud 경로를 돈다.
//  L1 localStorage 세이브(bt_save_v2) / L2 cloudSave payload: 기기 ID는 원장 4종(coinLedger·itemLedger.*의 earned/spent)
//     **키**로만 나타나고, 그 밖의 키·값·최상위 필드(deviceId·dev·bt_device_id)에는 없다.
//  L3 기기 A의 payload를 빈 저장소(새 기기·재설치)에서 받으면 새 ID를 만들고, A의 원장 항목은 바뀌지 않는다.
// 원본 index.html은 건드리지 않고 mock_bridge.html을 주입한 사본을 임시 폴더에서 서빙한다.
//   cd tool/webtest && node device_id_flow.mjs [index.html 경로]
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const src = path.resolve(process.argv[2] || path.join(www, 'index.html'));
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-device-id-'));
const seed = '<script>try { const c = sessionStorage.getItem("seedCloud"); if (c) window.__cloud.A = JSON.parse(c); } catch (e) {}</script>';
fs.writeFileSync(path.join(root, 'index.html'), fs.readFileSync(src, 'utf8')
  .replace('<head>', '<head>' + fs.readFileSync(path.join(here, 'mock_bridge.html'), 'utf8') + seed));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const PORT = 8094;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const errors = [];

const LEDGER_KEY_PATHS = [/^coinLedger\.(earned|spent)$/, /^itemLedger\.(revive|shield|booster)\.(earned|spent)$/];
function leaks(obj, id) {
  const bad = [];
  (function walk(o, p) {
    if (o && typeof o === 'object') {
      for (const k of Object.keys(o)) {
        const kp = p ? p + '.' + k : k;
        if (k.includes(id) && !(k === id && LEDGER_KEY_PATHS.some(re => re.test(p)))) bad.push('key:' + kp);
        walk(o[k], kp);
      }
    } else if (typeof o === 'string' && o.includes(id)) bad.push('value:' + p);
  })(obj, '');
  for (const k of ['deviceId', 'dev', 'device', 'bt_device_id']) if (obj && k in obj) bad.push('top:' + k);
  return bad;
}
// 검사기 자체 확인(실패할 수 있는 검사인지)
ok(leaks({ deviceId: 'dx1234567' }, 'dx1234567').length > 0 && leaks({ a: { b: 'dx1234567' } }, 'dx1234567').length > 0
  && leaks({ coinLedger: { earned: { dx1234567: 1 } } }, 'dx1234567').length === 0, '유출 검사기 양성·음성 대조');

async function open(cloud, local) {
  const ctx = await browser.newContext({ viewport: { width: 360, height: 800 } });
  await ctx.addInitScript(([c, l]) => {
    if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    if (c) sessionStorage.setItem('seedCloud', JSON.stringify(c));
    if (l) localStorage.setItem('bt_save_v2', JSON.stringify(l));
  }, [cloud, local]);
  const page = await ctx.newPage();
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(`http://localhost:${PORT}/index.html`);
  await page.waitForFunction(() => typeof _cloudReady !== 'undefined' && _cloudReady === true, null, { timeout: 15000 });
  return { ctx, page };
}
const lastCloudSave = page => page.evaluate(() => {
  const c = window.__calls.filter(x => x[0] === 'cloudSave'); return c.length ? c[c.length - 1][1] : null; });

// ── 기기 A: 구 버전 세이브(원장 없음)로 시작 → 코인·아이템 획득·사용 → 저장·클라우드 백업 ──
const A = await open(null, { coins: 300, nickname: 'Tester', nickSet: true, items: { revive: 2, shield: 1 }, boosterRuns: 2 });
await A.page.evaluate(() => {
  addCoins(100); spendCoins(40); addItem('shield', 1); addItem('booster', 3); useItem('booster'); useItem('revive'); save();
});
await A.page.waitForTimeout(3000);   // cloudPushDebounced 2.5초
const idA = await A.page.evaluate(() => localStorage.getItem('bt_device_id'));
ok(/^d[a-z0-9]{6,24}$/.test(idA || ''), 'A 기기 ID 생성·bt_device_id 저장: ' + idA);
const localA = await A.page.evaluate(() => JSON.parse(localStorage.getItem('bt_save_v2')));
const payloadA = await lastCloudSave(A.page);
ok(localA.coinLedger.earned[idA] === 100 && localA.itemLedger.booster.spent[idA] === 1, 'L1 원장 키로는 실제로 쓰임');
ok(leaks(localA, idA).length === 0, 'L1 localStorage 세이브에 원장 키 밖 유출 0: ' + JSON.stringify(leaks(localA, idA)));
ok(!!payloadA, 'L2 cloudSave 호출됨');
ok(payloadA && leaks(payloadA, idA).length === 0, 'L2 cloudSave payload에 원장 키 밖 유출 0: ' + JSON.stringify(payloadA && leaks(payloadA, idA)));
ok(localA.coins === 360 && localA.items.revive === 1 && localA.items.shield === 2 && localA.boosterRuns === 4,
  '수량 보존(코인 300+100−40=360, 부활 1, 보호막 2, 부스터 2+3−1=4): ' + JSON.stringify([localA.coins, localA.items, localA.boosterRuns]));
// 재실행해도 같은 ID(다시 만들지 않음)
await A.page.reload(); await A.page.waitForFunction(() => _cloudReady === true);
ok(await A.page.evaluate(() => deviceId()) === idA, '재실행 후 같은 기기 ID');
await A.ctx.close();

// ── 기기 B: 빈 저장소(새 기기·재설치) + 클라우드에 A payload ──
const B = await open(payloadA, null);
const pick = (s, id) => JSON.stringify([s.coinLedger.earned[id], s.coinLedger.spent[id],
  ...['revive', 'shield', 'booster'].flatMap(k => [s.itemLedger[k].earned[id], s.itemLedger[k].spent[id]])]);
const beforeB = await B.page.evaluate(() => JSON.parse(JSON.stringify(SAVE)));
ok(beforeB.coins === 360 && beforeB.items.revive === 1 && beforeB.boosterRuns === 4, 'L3 새 기기 복원 수량 = A: ' + JSON.stringify([beforeB.coins, beforeB.items, beforeB.boosterRuns]));
await B.page.evaluate(() => { addCoins(10); useItem('shield'); save(); });
await B.page.waitForTimeout(3000);
const idB = await B.page.evaluate(() => deviceId());
const afterB = await B.page.evaluate(() => JSON.parse(JSON.stringify(SAVE)));
ok(idB !== idA && /^d[a-z0-9]{6,24}$/.test(idB), 'L3 새 기기는 다른 ID: ' + idB);
ok(pick(afterB, idA) === pick(payloadA, idA), 'L3 A의 원장 항목 불변: ' + pick(afterB, idA));
ok(afterB.coinLedger.earned[idB] === 10 && afterB.itemLedger.shield.spent[idB] === 1, 'L3 새 획득·사용은 B 키에 쌓임');
const payloadB = await lastCloudSave(B.page);
ok(payloadB && leaks(payloadB, idB).length === 0, 'L2 B payload 유출 0');
await B.ctx.close();

ok(errors.length === 0, '스크립트 예외 0건: ' + JSON.stringify(errors));
await browser.close(); server.close();
console.log(fails.length ? '\nFAILED ' + fails.length : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
