// #367 출석 연속일수 웹 회귀 — 목 브리지 + 헤드리스 Chrome(시계 오프셋 window.__setOff).
//  AC1~AC18: 첫 수령·연속·끊김(D1 표시=지급)·같은 날 재수령·7일 완주 표시(D2)·순환·시계/시간대 가드·자정·
//            클라우드 (last, streak) 쌍 병합(D3)·깨진 값·v1/v2 전환·구 날짜 형식
//   cd tool/webtest && node daily_streak_flow.mjs        종료 코드: 모두 통과 0, 실패 1
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-v367-'));
const html = fs.readFileSync(path.join(www, 'index.html'), 'utf8');
const inject = `<script>
(() => { const RD = Date; let off = 0; window.__setOff = ms => { off = ms; };
  function FD(...a) { if (!(this instanceof FD)) return RD(); return a.length ? new RD(...a) : new RD(RD.now() + off); }
  FD.prototype = RD.prototype; FD.now = () => RD.now() + off; FD.UTC = RD.UTC; FD.parse = RD.parse; window.Date = FD; })();
window.__calls = []; window.__rc = {};
window.flutter_inappwebview = { callHandler: async function (name) {
  const args = [].slice.call(arguments, 1);
  window.__calls.push([name].concat(args.map(a => (a && typeof a === 'object') ? JSON.parse(JSON.stringify(a)) : a)));
  await new Promise(r => setTimeout(r, 10));
  switch (name) {
    case 'getAccountState': return { enabled: true, uid: 'A', linked: false, isAnonymous: true, providers: [], appleAvailable: false };
    case 'getRemoteConfig': return Object.assign({ ready: true }, window.__rc);
    default: return null;
  }
} };
</script>`;
fs.writeFileSync(path.join(root, 'index.html'), html.replace('<head>', '<head>' + inject));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const PORT = 8099;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const DAY = 86400000;

const { page, ctx } = await (async () => {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', e => errors.push(e.message)); page.__errors = errors;
  await page.goto(`http://localhost:${PORT}/index.html?lang=en`); await page.waitForTimeout(1200);
  if (await page.isVisible('#nickmodal')) { await page.click('#nickSkip'); await page.waitForTimeout(100); }
  return { page, ctx };
})();

// 새 세이브 + 오프셋 0에서 시작. daily를 지정하고 데일리 화면을 연다. 원장 스냅샷을 돌려준다.
const reset = (daily, off = 0) => page.evaluate(([daily, off]) => {
  window.__setOff(off); localStorage.removeItem('bt_save_v2'); SAVE = load(); rolloverDay();
  const T = currentDayKey(), D = n => { let k = T; for (let i = 0; i < n; i++) k = prevDayKey(k); return k; };
  if (daily) SAVE.daily = { last: daily.ago === null ? '' : D(daily.ago), streak: daily.streak };
  window.__calls.length = 0; renderDaily(); showScreen('daily'); refreshMeta();
  return T;
}, [daily, off]);
const view = () => page.evaluate(() => ({
  streakTxt: $('dailyStreak').textContent, btn: $('claimDaily').textContent, dis: $('claimDaily').disabled,
  checks: document.querySelectorAll('#dayGrid .dc').length, badge: $('dailyBadge').textContent,
  coins: SAVE.coins, inv: JSON.stringify([SAVE.items, SAVE.boosterRuns]), daily: Object.assign({}, SAVE.daily), today: currentDayKey(),
  claims: window.__calls.filter(c => c[0] === 'logEvent' && c[1] === 'daily_claim').length,
}));
const claim = async () => { await page.click('#claimDaily', { force: true }); await page.waitForTimeout(60); return view(); };

// AC1 첫 실행
{ const T = await reset(null); const a = await view(); const b = await claim();
  ok(a.streakTxt === '🔥 0-day streak' && a.btn === 'Claim Day 1 Reward' && a.checks === 0, `AC1 표시 0일·Day1 (${a.streakTxt} / ${a.btn})`);
  ok(b.coins - a.coins === 30 && b.daily.streak === 1 && b.daily.last === T, `AC1 +30, streak 1, last=T ${JSON.stringify(b.daily)}`); }
// AC2 어제 받음 streak 3 → Day4 부스터
{ await reset({ ago: 1, streak: 3 }); const a = await view(); const b = await claim();
  ok(a.streakTxt === '🔥 3-day streak' && a.btn === 'Claim Day 4 Reward' && a.checks === 3, `AC2 표시 3일·Day4·✓3 (${a.checks})`);
  ok(b.coins === a.coins && b.inv !== a.inv && b.daily.streak === 4, `AC2 부스터 지급(코인 변화 없음), streak 4 ${b.inv}`); }
// AC3·AC4 (D1) 3일 전 streak 5 → 표시 0일·Day1, 지급 30
{ await reset({ ago: 3, streak: 5 }); const a = await view();
  ok(a.streakTxt === '🔥 0-day streak' && a.checks === 0 && a.btn === 'Claim Day 1 Reward' && +a.badge >= 1, `AC3 끊김 → 0일·✓0·Day1·배지 ${a.badge} (${a.streakTxt} / ${a.btn})`);
  const b = await claim();
  ok(b.coins - a.coins === 30 && b.inv === a.inv && b.daily.streak === 1, `AC4 표시 Day1 = 지급 +30, streak 1`); }
// AC5 오늘 받음 → 강제 클릭·직접 onclick 호출해도 0
{ await reset({ ago: 0, streak: 4 }); const a = await view();
  await page.click('#claimDaily', { force: true }); await page.evaluate(() => { $('claimDaily').onclick(); $('claimDaily').onclick(); });
  await page.waitForTimeout(60); const b = await view();
  ok(a.dis && a.btn === 'Claimed today ✓' && b.coins === a.coins && b.inv === a.inv && b.daily.streak === 4 && b.claims === 0, 'AC5 같은 날 재수령 0회'); }
// AC6 (D2) 어제 streak 6 → 7일차 300, ✓7칸
{ await reset({ ago: 1, streak: 6 }); const a = await view(); const b = await claim();
  ok(a.btn === 'Claim Day 7 Reward' && b.coins - a.coins === 300 && b.daily.streak === 7, `AC6 +300, streak 7`);
  ok(b.checks === 7 && b.dis && b.btn === 'Claimed today ✓', `AC6 완주 당일 ✓${b.checks}칸`);
  // AC7 다음 날 → 7일 표시, ✓0, Day1 → +30, streak 8
  await page.evaluate(d => { window.__setOff(d); renderDaily(); }, DAY); const c = await view();
  ok(c.streakTxt === '🔥 7-day streak' && c.checks === 0 && c.btn === 'Claim Day 1 Reward', `AC7 다음 날 7일·✓0·Day1 (${c.streakTxt}/${c.checks})`);
  const d = await claim(); ok(d.coins - c.coins === 30 && d.daily.streak === 8, `AC7 +30, streak 8`); }
// AC8 T에 받음 → 시계 −1일: 비활성 + dm_guard_block{clock_back} 1회
{ await reset({ ago: 1, streak: 2 }); await claim();
  await page.evaluate(d => { window.__calls.length = 0; window.__setOff(-d); renderDaily(); refreshMeta(); }, DAY); const a = await view();
  const gb = await page.evaluate(() => window.__calls.filter(c => c[0] === 'logEvent' && c[1] === 'dm_guard_block').map(c => c[2].reason));
  ok(a.dis && a.streakTxt === '🔥 3-day streak' && gb.length === 1 && gb[0] === 'clock_back', `AC8 시계 역행 → 불가·연속 유지 ${JSON.stringify(gb)}`); }
// AC9 T에 받음 → 서쪽 시간대(날짜 −1): 가드 단계에서 tz_back, 재수령 불가
{ await reset({ ago: 1, streak: 2 }); await claim();
  const r = await page.evaluate(() => { const tg = { maxSeenMs: SAVE.timeGuard.maxSeenMs, dayKey: SAVE.timeGuard.dayKey };
    const why = timeGuardStep(tg, Date.now(), prevDayKey(SAVE.timeGuard.dayKey));   // 시각은 같고 현지 날짜만 하루 전
    return { why, dk: tg.dayKey, can: normDay(SAVE.daily.last) < tg.dayKey }; });
  ok(r.why === 'tz_back' && !r.can, `AC9 시간대 역행 → ${r.why}, 재수령 불가`); }
// AC10 23:59 → 00:01 + visibilitychange: 전날 받았으면 연속 유지하며 수령 가능
{ const off = await page.evaluate(() => { const now = new Date(); const t = new Date(now); t.setHours(23, 59, 0, 0); return t - now + (t < now ? 86400000 : 0); });
  await reset({ ago: 1, streak: 1 }, off); await claim();   // 23:59에 2일째 수령
  await page.evaluate(o => { window.__setOff(o + 2 * 60000); document.dispatchEvent(new Event('visibilitychange')); renderDaily(); }, off);
  const a = await view(); const b = await claim();
  ok(!a.dis && a.btn === 'Claim Day 3 Reward' && b.daily.streak === 3 && b.coins - a.coins === 80, `AC10 자정 경과 → Day3 +80, streak ${b.daily.streak}`); }
// AC11 +1일 선수령 → 원래 시각: 잠김, 이중 지급 없음
{ await reset({ ago: 1, streak: 1 }); await claim();
  await page.evaluate(d => { window.__setOff(d); renderDaily(); }, DAY); const a = await view(); const b = await claim();
  await page.evaluate(() => { window.__setOff(0); renderDaily(); }); const c = await view();
  await page.click('#claimDaily', { force: true }); await page.waitForTimeout(60); const d = await view();
  ok(!a.dis && b.daily.streak === 3 && c.dis && d.coins === c.coins && d.daily.streak === 3, `AC11 앞당김 후 복귀 → 잠김, 연속 3 유지·추가 지급 없음 (${c.streakTxt})`); }
// AC12~16 (D3) 클라우드 병합
const merge = (local, cloud) => page.evaluate(([local, cloud]) => {
  const T = currentDayKey(), D = n => { let k = T; if (n < 0) { const d = dateOfKey(T); d.setDate(d.getDate() - n); return dayKeyOf(d); } for (let i = 0; i < n; i++) k = prevDayKey(k); return k; };
  SAVE.daily = local ? { last: D(local[0]), streak: local[1] } : { last: '', streak: 0 };
  const c = Array.isArray(cloud) ? { daily: { last: D(cloud[0]), streak: cloud[1] } } : { daily: cloud };
  let err = ''; try { mergeCloud(c); } catch (e) { err = e.message; }
  renderDaily(); return { err, daily: Object.assign({}, SAVE.daily), T, exp: local ? D(local[0]) : '' };
}, [local, cloud]);
{ await reset(null); const m = await merge(null, [1, 4]); const a = await view(); const b = await claim();
  ok(a.streakTxt === '🔥 4-day streak' && a.btn === 'Claim Day 5 Reward' && b.coins - a.coins === 120 && b.daily.streak === 5, `AC12 클라우드 {T-1,4} → Day5 +120, streak 5`); }
{ await reset(null); await merge(null, [0, 4]); const a = await view(); await page.click('#claimDaily', { force: true }); await page.waitForTimeout(60); const b = await view();
  ok(a.dis && a.btn === 'Claimed today ✓' && b.coins === a.coins && b.claims === 0, 'AC13 클라우드 {T,4} → 같은 날 재수령 불가'); }
{ await reset(null); const m = await merge([0, 2], [1, 9]);
  ok(m.daily.last === m.T && m.daily.streak === 2, `AC14 로컬 {T,2} 유지 ${JSON.stringify(m.daily)}`);
  const m2 = await merge([1, 3], [1, 5]); ok(m2.daily.streak === 5, `AC14b last 같으면 streak 큰 쪽 ${m2.daily.streak}`); }
{ await reset(null); const m = await merge([1, 3], [-5, 30]);
  ok(m.daily.streak === 3 && m.daily.last === m.exp, `AC15 미래 클라우드 무시 ${JSON.stringify(m.daily)}`); }
{ await reset(null); const bad = [null, 'x', 5, { last: 'abc', streak: 3 }, { last: '2020-01-01', streak: -1 }, { last: '2020-01-01', streak: 1.5 }, { last: '2020-01-01' }];
  let allOk = true;
  for (const b of bad) { const m = await merge([1, 3], b); if (m.err || m.daily.streak !== 3 || m.daily.last !== m.exp) { allOk = false; console.log('  bad', JSON.stringify(b), JSON.stringify(m)); } }
  const m = await merge([1, 3], undefined); ok(allOk && !m.err && m.daily.streak === 3, 'AC16 깨진 클라우드 daily 무시·예외 없음'); }
// AC17 v1↔v2 전환: 출석 변화 없음
{ await reset({ ago: 1, streak: 2 }); const a = await view();
  await page.evaluate(async () => { window.__rc = { dmV2: true }; await applyRemoteConfig(); window.__rc = { dmV2: false }; await applyRemoteConfig(); window.__rc = { dmV2: true }; await applyRemoteConfig(); });
  const b = await view(); const c = await claim();
  await page.evaluate(async () => { window.__rc = { dmV2: false }; await applyRemoteConfig(); renderDaily(); });
  await page.click('#claimDaily', { force: true }); await page.waitForTimeout(60); const d = await view();
  ok(JSON.stringify(a.daily) === JSON.stringify(b.daily) && c.daily.streak === 3 && c.claims === 1 && d.claims === 1 && d.coins === c.coins, 'AC17 v1/v2 전환 → 출석 상태 불변·지급 1회'); }
// AC18 구 형식 last 정규화
{ const r = await page.evaluate(() => { window.__setOff(0);
    const T = currentDayKey(), y = prevDayKey(T).split('-'), old = y[0] + '-' + (+y[1]) + '-' + (+y[2]);
    localStorage.setItem('bt_save_v2', JSON.stringify({ daily: { last: old, streak: 2 }, nickSet: true })); SAVE = load(); rolloverDay(); renderDaily();
    const out = { old, last: SAVE.daily.last, y: prevDayKey(T), btn: $('claimDaily').textContent };
    localStorage.setItem('bt_save_v2', JSON.stringify({ daily: { last: '2026-1-5', streak: 2 }, nickSet: true })); SAVE = load(); rolloverDay(); renderDaily();
    out.padded = SAVE.daily.last; out.btn2 = $('claimDaily').textContent; return out; });
  ok(r.last === r.y && r.btn === 'Claim Day 3 Reward', `AC18 어제(${r.old}) → ${r.last}, ${r.btn}`);
  ok(r.padded === '2026-01-05' && r.btn2 === 'Claim Day 1 Reward', `AC18 구 형식 2026-1-5 → ${r.padded}, 끊김 판정 ${r.btn2}`); }

ok(page.__errors.length === 0, 'JS 오류 없음 ' + JSON.stringify(page.__errors));
await ctx.close(); await browser.close(); server.close();
console.log(fails.length ? `\n${fails.length} FAILED` : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
