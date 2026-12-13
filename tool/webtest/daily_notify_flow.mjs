// #368 출석 알림 동기화 웹 회귀 — 목 브리지 + 헤드리스 Chrome(시계 오프셋 window.__setOff).
//  N1 지급 직후 dailyClaimed(오늘 dayKey) 1회 · N2 이미 받은 날 재클릭은 호출 없음
//  N3 시작/클라우드 동기화(cloudResync) 뒤 dailyClaimed(SAVE.daily.last) — AC13 (#367 dailyMerge가 있으면 클라우드 오늘 값)
//  N4 last가 비어 있으면 호출 없음 · N5 브리지 없음(브라우저)에서 출석 받기 에러 없음 — AC12
//  N6 시계를 하루 앞당긴 가드 날짜에서 받으면 그 가드 dayKey를 보낸다(네이티브가 D ≤ last 규칙으로 제외)
//   cd tool/webtest && node daily_notify_flow.mjs        종료 코드: 모두 통과 0, 실패 1
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-v368-'));
const html = fs.readFileSync(path.join(www, 'index.html'), 'utf8');
const clock = `<script>
(() => { const RD = Date; let off = 0; window.__setOff = ms => { off = ms; };
  function FD(...a) { if (!(this instanceof FD)) return RD(); return a.length ? new RD(...a) : new RD(RD.now() + off); }
  FD.prototype = RD.prototype; FD.now = () => RD.now() + off; FD.UTC = RD.UTC; FD.parse = RD.parse; window.Date = FD; })();
</script>`;
const bridge = `<script>
window.__calls = []; window.__cloud = null;
window.flutter_inappwebview = { callHandler: async function (name) {
  const args = [].slice.call(arguments, 1);
  window.__calls.push([name].concat(args.map(a => (a && typeof a === 'object') ? JSON.parse(JSON.stringify(a)) : a)));
  await new Promise(r => setTimeout(r, 10));
  switch (name) {
    case 'getAccountState': return { enabled: true, uid: 'A', linked: false, isAnonymous: true, providers: [], appleAvailable: false };
    case 'getRemoteConfig': return { ready: true };
    case 'cloudLoad': return window.__cloud;
    case 'dailyClaimed': return true;
    default: return null;
  }
} };
</script>`;
fs.writeFileSync(path.join(root, 'app.html'), html.replace('<head>', '<head>' + clock + bridge));
fs.writeFileSync(path.join(root, 'web.html'), html.replace('<head>', '<head>' + clock));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const PORT = 8098;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const DAY = 86400000;

async function open(file) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', e => errors.push(e.message)); page.__errors = errors;
  await page.goto(`http://localhost:${PORT}/${file}?lang=en`); await page.waitForTimeout(1500);
  if (await page.isVisible('#nickmodal')) { await page.click('#nickSkip'); await page.waitForTimeout(100); }
  return { page, ctx };
}
// 새 세이브 + 오프셋. daily.ago: 오늘로부터 며칠 전(null = 빈 last). 오늘(가드) dayKey를 돌려준다.
const reset = (page, daily, off = 0) => page.evaluate(([daily, off]) => {
  window.__setOff(off); localStorage.removeItem('bt_save_v2'); SAVE = load(); rolloverDay();
  const T = currentDayKey(); let k = T; for (let i = 0; i < (daily ? daily.ago || 0 : 0); i++) k = prevDayKey(k);
  if (daily) SAVE.daily = { last: daily.ago === null ? '' : k, streak: daily.streak };
  if (window.__calls) window.__calls.length = 0; renderDaily(); showScreen('daily'); refreshMeta();
  return T;
}, [daily, off]);
const notifies = page => page.evaluate(() => (window.__calls || []).filter(c => c[0] === 'dailyClaimed').map(c => c[1]));
const claim = async page => { await page.click('#claimDaily', { force: true }); await page.waitForTimeout(80); };

{ const { page, ctx } = await open('app.html');
  // 시작 동기화(cloudSyncOnStart → cloudResync)가 끝난 뒤의 호출은 N3에서 따로 본다.
  // N1 어제 받음 → 오늘 받기 → dailyClaimed(T) 정확히 1회
  { const T = await reset(page, { ago: 1, streak: 2 }); await claim(page); const n = await notifies(page);
    ok(n.length === 1 && n[0] === T, `N1 지급 직후 dailyClaimed('${T}') 1회 (${JSON.stringify(n)})`);
  // N2 같은 날 다시 클릭(버튼 비활성·직접 onclick) → 추가 호출 없음
    await page.evaluate(() => { $('claimDaily').onclick(); $('claimDaily').onclick(); }); await page.waitForTimeout(60);
    const n2 = await notifies(page);
    ok(n2.length === 1, `N2 이미 받은 날 재수령 시도 → 추가 호출 없음 (${n2.length})`); }
  // N3 클라우드에 오늘 받은 기록 → cloudResync 뒤 dailyClaimed(SAVE.daily.last)
  { const T = await reset(page, { ago: 3, streak: 1 });
    await page.evaluate(T => { window.__cloud = { daily: { last: T, streak: 5 } }; }, T);
    await page.evaluate(() => cloudResync()); await page.waitForTimeout(80);
    const n = await notifies(page); const st = await page.evaluate(() => ({ last: SAVE.daily.last, merge: typeof dailyMerge === 'function' }));
    ok(n.length === 1 && n[0] === st.last, `N3 cloudResync 뒤 dailyClaimed(SAVE.daily.last='${st.last}') 1회 (${JSON.stringify(n)})`);
    if (st.merge) ok(n[0] === T, `N3b #367 dailyMerge 반영 → 클라우드 오늘 값 '${T}' 전달 (AC13)`);
    else console.log('SKIP N3b #367 dailyMerge 미반영 트리(클라우드 daily 병합 없음) — #367 반영 후 다시 실행');
    await page.evaluate(() => { window.__cloud = null; }); }
  // N4 last 비어 있음 → cloudResync 해도 호출 없음
  { await reset(page, { ago: null, streak: 0 }); await page.evaluate(() => cloudResync()); await page.waitForTimeout(80);
    const n = await notifies(page); ok(n.length === 0, `N4 빈 last → 호출 없음 (${JSON.stringify(n)})`); }
  // N6 시계를 1일 앞당겨 받으면 가드 날짜(T+1)를 보낸다
  { const T1 = await reset(page, { ago: 1, streak: 0 }, DAY); await claim(page); const n = await notifies(page);
    ok(n.length === 1 && n[0] === T1, `N6 앞당긴 가드 날짜 '${T1}' 전달 (${JSON.stringify(n)})`); }
  ok(page.__errors.length === 0, `앱(목 브리지) 페이지 에러 없음 ${JSON.stringify(page.__errors)}`);
  await ctx.close(); }

// N5 브라우저(브리지 없음)
{ const { page, ctx } = await open('web.html');
  const T = await reset(page, { ago: 1, streak: 0 }); await claim(page);
  const last = await page.evaluate(() => SAVE.daily.last);
  ok(last === T && page.__errors.length === 0, `N5 브리지 없음: 출석 정상(last=${last}), 에러 없음 ${JSON.stringify(page.__errors)}`);
  await ctx.close(); }

await browser.close(); server.close();
console.log(fails.length ? `\n${fails.length} FAIL` : '\nALL PASS');
process.exit(fails.length ? 1 : 0);
