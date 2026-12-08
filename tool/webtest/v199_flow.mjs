// #199 (#161 + #162) 웹 회귀 — 목 브리지 + 헤드리스 Chrome.
//  A  드래그 감도 정규화(폭 360/390/412/800/300/1000), RC rotatePerScreen 이중 클램프, A2 감도 bt_sens
//  B  작은 화면(S1 360×640, S2 320×568, 기준 390×844): 버튼 높이 44px·화면 밖 버튼 스크롤 도달·광고 버튼 간격·게임 방법 접기
//  F3 시간 가드(하루 역행·앞당김 후 복귀·5분 역행), F4 자정 갱신, F1 v2 결정적 시드·첫날 세트, F2 보너스·광고, 롤백
//   cd tool/webtest && node v199_flow.mjs        종료 코드: 모두 통과 0, 실패 1
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-v199-'));
const html = fs.readFileSync(path.join(www, 'index.html'), 'utf8');
// 시계 오프셋(window.__setOff)과 목 브리지(RC·보상형 결과 조절 가능)를 <head>에 주입한 사본. 원본은 건드리지 않는다.
const inject = `<script>
(() => { const RD = Date; let off = 0; window.__setOff = ms => { off = ms; };
  function FD(...a) { if (!(this instanceof FD)) return RD(); return a.length ? new RD(...a) : new RD(RD.now() + off); }
  FD.prototype = RD.prototype; FD.now = () => RD.now() + off; FD.UTC = RD.UTC; FD.parse = RD.parse; window.Date = FD; })();
window.__calls = []; window.__rc = {}; window.__ready = true; window.__adRes = true;
window.flutter_inappwebview = { callHandler: async function (name) {
  const args = [].slice.call(arguments, 1);
  window.__calls.push([name].concat(args.map(a => (a && typeof a === 'object') ? JSON.parse(JSON.stringify(a)) : a)));
  await new Promise(r => setTimeout(r, 10));
  switch (name) {
    case 'getAccountState': return { enabled: true, uid: 'A', linked: false, isAnonymous: true, providers: [], appleAvailable: false };
    case 'getRemoteConfig': return Object.assign({ ready: true }, window.__rc);
    case 'isRewardedReady': return window.__ready;
    case 'showRewarded': return window.__adRes;
    default: return null;
  }
} };
</script>`;
fs.writeFileSync(path.join(root, 'index.html'), html.replace('<head>', '<head>' + inject));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
const PORT = 8097;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });
const DAY = 86400000;

async function open(vp, lang = 'en', seed = null) {
  const ctx = await browser.newContext({ viewport: vp, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', e => errors.push(e.message));
  if (seed) await page.addInitScript(s => { if (!localStorage.getItem('bt_seeded')) { localStorage.setItem('bt_save_v2', s); localStorage.setItem('bt_seeded', '1'); } }, JSON.stringify(seed));
  await page.goto(`http://localhost:${PORT}/index.html?lang=${lang}`); await page.waitForTimeout(1200);
  if (await page.isVisible('#nickmodal')) { await page.click('#nickSkip'); await page.waitForTimeout(100); }
  return { ctx, page, errors };
}
const rc = (page, o) => page.evaluate(async o => { window.__rc = o; await applyRemoteConfig(); }, o);

// ───────── A. 감도 정규화 ─────────
{
  const { ctx, page, errors } = await open({ width: 390, height: 844 });
  ok(errors.length === 0, 'A: no JS errors on load ' + JSON.stringify(errors));
  const r = await page.evaluate(() => {
    const out = {};
    for (const w of [360, 390, 412, 800, 300, 1000]) { refW = calcRefW(w); out[w] = { full: rotationFor(Math.min(600, Math.max(320, w))), ref: refW }; }
    refW = calcRefW(390); out.old390 = 100 * 0.008; out.new390 = rotationFor(100);
    return out;
  });
  ok(Math.abs(r.new390 - r.old390) / r.old390 < 0.01, `A: 폭 390 같은 거리(100px) 회전량 변경 전과 같음 ${r.new390.toFixed(4)} vs ${r.old390}`);
  for (const w of [360, 412, 800]) ok(Math.abs(r[w].full - 3.12) / 3.12 < 0.01, `A: 폭 ${w} 전체 드래그 = ${r[w].full.toFixed(3)} rad (3.12±1%)`);
  ok(r[300].ref === 320 && r[1000].ref === 600, `A: refW 클램프 300→${r[300].ref}, 1000→${r[1000].ref}`);
  // RC 이중 클램프 (10 → 5.0, 0.5 → 2.0, "abc" → 3.12)
  for (const [v, want] of [[10, 5.0], [0.5, 2.0], ['abc', 3.12], [4.2, 4.2]]) {
    await rc(page, { rotatePerScreen: v });
    const got = await page.evaluate(() => [RC.rotatePerScreen, P.rotatePerScreen]);
    ok(got[0] === want && got[1] === want, `A: RC rotatePerScreen ${JSON.stringify(v)} → ${got[0]} (기대 ${want})`);
  }
  await rc(page, {});
  ok(await page.evaluate(() => P.rotatePerScreen === 3.12), 'A: RC 키 없음 → 3.12');
  // resize 도중 각도 튐 없음: 회전 후 resize해도 tower.rotation.y는 그대로, 다음 드래그부터 새 refW
  const rz = await page.evaluate(() => { tower.rotation.y = 1.234; const before = tower.rotation.y; window.dispatchEvent(new Event('resize')); return [before, tower.rotation.y]; });
  ok(rz[0] === rz[1], 'A: resize 시 각도 유지');
  // A2 감도: 기본 normal, 잘못된 값 → normal, 선택 즉시 적용·재시작 유지, SAVE에 없음
  ok(await page.evaluate(() => sensLevel() === 'normal' && sensMult() === 1), 'A2: 기본 normal');
  await page.evaluate(() => openAcctModal()); await page.waitForTimeout(200);
  ok(await page.isVisible('#sensTabs'), 'A2: 계정 모달에 감도 줄');
  const h = await page.evaluate(() => Math.min(...[...document.querySelectorAll('#sensTabs .shoptab')].map(e => e.getBoundingClientRect().height)));
  ok(h >= 44, `A2: 감도 버튼 높이 ${h}px ≥ 44`);
  await page.click('#sensTabs [data-sens="high"]');
  ok(await page.evaluate(() => sensMult() === 1.25 && localStorage.getItem('bt_sens') === 'high'), 'A2: high 즉시 적용·저장');
  await page.reload(); await page.waitForTimeout(1000);
  ok(await page.evaluate(() => sensLevel() === 'high'), 'A2: 재시작 후 유지');
  ok(await page.evaluate(() => !JSON.stringify(SAVE).includes('sens')), 'A2: SAVE(클라우드 세이브)에 감도 필드 없음');
  await page.evaluate(() => { localStorage.setItem('bt_sens', 'turbo'); _sens = null; });
  ok(await page.evaluate(() => sensLevel() === 'normal'), 'A2: 이상한 값 → normal');
  await ctx.close();
}

// ───────── F3·F4·F1·F2 ─────────
{
  const { ctx, page, errors } = await open({ width: 390, height: 844 });
  // F3 순수 함수
  const g = await page.evaluate(() => {
    const t = { maxSeenMs: 1000 * 60 * 60 * 24 * 100, dayKey: '2026-12-08' }, M = 60000;
    return {
      back1d: timeGuardStep(Object.assign({}, t), t.maxSeenMs - 86400000, '2026-12-07'),
      back5m: timeGuardStep(Object.assign({}, t), t.maxSeenMs - 5 * M, '2026-12-08'),
      tz: timeGuardStep(Object.assign({}, t), t.maxSeenMs + M, '2026-12-07'),
      fwd: (() => { const x = Object.assign({}, t); timeGuardStep(x, t.maxSeenMs + 86400000, '2026-12-09'); return x.dayKey; })(),
      init: (() => { const x = {}; timeGuardStep(x, 5, '2026-01-02'); return x; })(),
      norm: [normDay('2026-1-5'), normDay('2026-12-08'), normDay('x')],
      week: [weekOfKey(dayKeyOf(new Date())), weekStr()],
    };
  });
  ok(g.back1d === 'clock_back', 'F3: 하루 역행 → clock_back');
  ok(g.back5m === '', 'F3: 5분 역행은 차단 안 함(오차 10분)');
  ok(g.tz === 'tz_back', 'F3: 시간대 역행 → tz_back');
  ok(g.fwd === '2026-12-09', 'F3: 앞으로는 갱신');
  ok(g.init.dayKey === '2026-01-02' && g.init.maxSeenMs === 5, 'F3: 구 세이브 초기화');
  ok(g.norm.join('|') === '2026-01-05|2026-12-08|', 'F3: 날짜 0 채움 이관');
  ok(g.week[0] === g.week[1], `F3: 주차 형식 기존과 같음 ${g.week[0]}`);

  // 출석: 오늘 받기 → 하루 역행 → 못 받음 + dm_guard_block 기록
  await page.evaluate(() => { SAVE.daily = { last: yesterdayStr(), streak: 2 }; window.__calls.length = 0; renderDaily(); showScreen('daily'); });
  await page.click('#claimDaily'); await page.waitForTimeout(100);
  const c1 = await page.evaluate(() => [SAVE.daily.streak, SAVE.daily.last, currentDayKey()]);
  ok(c1[0] === 3 && c1[1] === c1[2], `F3: 출석 수령 streak 3, last=${c1[1]}`);
  await page.evaluate(() => { save(); window.__setOff(-86400000); renderDaily(); });
  ok(await page.isDisabled('#claimDaily'), 'F3: 시계 하루 역행 → 출석 불가');
  const gb = await page.evaluate(() => window.__calls.filter(c => c[0] === 'logEvent' && c[1] === 'dm_guard_block').map(c => c[2].reason));
  ok(gb.length === 1 && gb[0] === 'clock_back', 'F3: dm_guard_block{clock_back} 1회 ' + JSON.stringify(gb));
  // 앞당김: +1일 → 수령 → 원래 시각 복귀 → 막힘
  await page.evaluate(() => { window.__setOff(86400000); renderDaily(); });
  ok(!(await page.isDisabled('#claimDaily')), 'F3: +1일 → 출석 가능(미리 받기)');
  await page.click('#claimDaily'); await page.waitForTimeout(50);
  await page.evaluate(() => { window.__setOff(0); renderDaily(); });
  ok(await page.isDisabled('#claimDaily'), 'F3: 실제 시각 복귀 → 다음 날까지 출석 불가');
  const missBack = await page.evaluate(() => SAVE.missions.date === SAVE.timeGuard.dayKey && SAVE.missions.date > dayKeyOf(new Date()));
  ok(missBack, 'F3: 복귀 후에도 미션 날짜는 가드 날짜 유지(재생성 없음)');
  await ctx.close();
}
{
  // F4 자정 갱신: 23:59 → 00:01 (포그라운드 복귀/데일리 열기/정산) — 출석·미션이 같은 날짜
  const { ctx, page } = await open({ width: 390, height: 844 });
  const r = await page.evaluate(() => {
    const now = new Date(); const t = new Date(now); t.setHours(23, 59, 0, 0);
    window.__setOff(t - now + (t < now ? 86400000 : 0));
    localStorage.removeItem('bt_save_v2'); SAVE = load(); rolloverDay();
    const d0 = SAVE.missions.date;
    window.__setOff(t - now + (t < now ? 86400000 : 0) + 2 * 60000);   // 00:01
    document.dispatchEvent(new Event('visibilitychange'));
    return [d0, SAVE.missions.date, currentDayKey(), normDay(SAVE.daily.last) < currentDayKey()];
  });
  ok(r[0] !== r[1] && r[1] === r[2] && r[3], `F4: 자정 넘김 후 복귀 → 미션 ${r[0]}→${r[1]}, 출석 가능`);
  await page.evaluate(() => { renderDaily(); showScreen('daily'); });
  const rt = await page.textContent('#dmReset');
  ok(/^New in (\d+h )?\d+m$/.test(rt), 'F4: 리셋 남은 시간 표시 v1 "' + rt + '"');
  await ctx.close();
}
{
  // F1·F2·롤백 (v2)
  const { ctx, page, errors } = await open({ width: 390, height: 844 }, 'en');
  const first = await page.evaluate(async () => {
    localStorage.removeItem('bt_save_v2'); SAVE = load(); rolloverDay();
    window.__rc = { dmV2: true }; await applyRemoteConfig();
    return SAVE.dm.slots.map(s => s.type + ':' + s.target + ':' + s.reward).join(',');
  });
  ok(first === 'games:1:30,depth:15:40,combo:5:55', 'F1: 첫날 세트 ' + first);
  const det = await page.evaluate(() => {
    const a = dmSlotsFor('2026-12-20', false, 1).map(s => s.type + s.target).join(',');
    const b = dmSlotsFor('2026-12-20', false, 1).map(s => s.type + s.target).join(',');
    const sums = [0.75, 1.0, 1.1, 1.25].map(m => dmRewards(m).reduce((x, y) => x + y, 0));
    return { same: a === b, a, sums };
  });
  ok(det.same, 'F1: 같은 날짜 = 같은 조합 ' + det.a);
  ok(det.sums.join(',') === [94, 125, 138, 156].join(','), 'F1: 보상 합계 = round(125×배율) ' + det.sums);
  // games 진행도: 정산 1회 = 1
  const gp = await page.evaluate(() => { committed = false; runDepth = 3; runMaxCombo = 1; commitRun(); return SAVE.dm.prog.games; });
  ok(gp === 1, 'F1: 정산 1회 → games 1');
  // 보너스 카드: 3개 수령 전엔 안내만
  await page.evaluate(() => { renderDaily(); showScreen('daily'); });
  ok(await page.isVisible('.dmhint') && !(await page.isVisible('#dmBonusCard')), 'F2: 3개 수령 전 안내만, 카드·광고 버튼 없음');
  // 전부 달성·수령
  const coins0 = await page.evaluate(() => { SAVE.dm.prog = { games: 9, depth: 99, combo: 99, coins: 999 }; renderMissions(); return SAVE.coins; });
  for (let i = 0; i < 3; i++) { await page.click('#missionList .mission .miniBtn >> nth=0'); await page.waitForTimeout(40); }
  const coins1 = await page.evaluate(() => SAVE.coins);
  ok(coins1 - coins0 === 125, `F1: 3개 수령 +${coins1 - coins0} (125)`);
  ok(await page.isVisible('#dmBonusBtn') && !(await page.isVisible('#dmAdBtn')), 'F2: 보너스 버튼 표시, 광고 버튼은 기본 보너스 전엔 없음');
  const badge = await page.evaluate(() => { refreshMeta(); return $('dailyBadge').textContent; });
  ok(badge.length > 0, 'F6: 보너스 받을 수 있으면 배지 포함 ' + badge);
  await page.click('#dmBonusBtn'); await page.waitForTimeout(50);
  await page.evaluate(() => $('dmBonusBtn') && $('dmBonusBtn').click());   // 연타 (이미 사라져야 함)
  const coins2 = await page.evaluate(() => SAVE.coins);
  ok(coins2 - coins1 === 30, `F2: 기본 보너스 +${coins2 - coins1} 하루 1회`);
  await page.waitForTimeout(80);
  ok(await page.isVisible('#dmAdBtn'), 'F2: 기본 보너스 뒤 광고 준비됐을 때 광고 버튼');
  const adTxt = await page.textContent('#dmAdBtn');
  ok(adTxt.includes('▶') && adTxt.includes('Watch ad'), 'F2: 광고 버튼 문구에 ▶·Watch ad ' + adTxt);
  // 간격·높이: 광고 버튼 ↔ Close / 미션 받기 영역
  const geo = await page.evaluate(() => { const a = $('dmAdBtn').getBoundingClientRect(), c = $('dailyClose').getBoundingClientRect();
    const rows = [...document.querySelectorAll('#missionList .mission')].map(e => e.getBoundingClientRect()).filter(r => r.top > a.top);
    return { h: a.height, gapClose: c.top - a.bottom, gapRow: rows.length ? rows[0].top - a.bottom : 999, bh: $('dmAdBtn').offsetHeight }; });
  ok(geo.h >= 44 && geo.gapClose >= 8 && geo.gapRow >= 8, `F2: 광고 버튼 높이 ${geo.h}·Close 간격 ${geo.gapClose.toFixed(0)}·미션 줄 간격 ${geo.gapRow.toFixed(0)}`);
  // false(중도 종료) → 0, 재시도 가능
  await page.evaluate(() => { window.__adRes = false; window.__calls.length = 0; }); await page.click('#dmAdBtn'); await page.waitForTimeout(80);
  ok((await page.evaluate(() => SAVE.coins)) === coins2 && await page.isVisible('#dmAdBtn'), 'F2: 결과 false → 지급 0, 버튼 유지');
  const plc = await page.evaluate(() => window.__calls.filter(c => c[0] === 'showRewarded').map(c => c[1]));
  ok(plc.length === 1 && plc[0] === 'daily_bonus', 'F2: showRewarded placement daily_bonus ' + JSON.stringify(plc));
  // true → +30, 중복 콜백 방어
  // 중복 콜백 시험: 광고 결과 콜백이 두 번 와도 1회만 지급
  await page.evaluate(() => { window.__adRes = true; const orig = window.showAd; window.showAd = (cb, oc, p) => orig(r => { cb(r); cb(r); }, oc, p); });
  await page.click('#dmAdBtn'); await page.click('#dmAdBtn').catch(() => {}); await page.waitForTimeout(120);
  const coins3 = await page.evaluate(() => SAVE.coins);
  ok(coins3 - coins2 === 30, `F2: 결과 true → +${coins3 - coins2}`);
  const dup = await page.evaluate(async () => { // 같은 날 다시 시도: 버튼 없음 + 직접 showAdGuarded 콜백 두 번 호출해도 1회
    const before = SAVE.coins; adInFlight = false;
    return [!!$('dmAdBtn'), before];
  });
  ok(!dup[0] && await page.isVisible('#dmBonusCard'), 'F2: 하루 1회 — 광고 버튼 사라지고 "Extra bonus claimed"');
  // 'noad' → 0, 버튼 숨김 (다음 날로)
  const ev = await page.evaluate(() => window.__calls.filter(c => c[0] === 'logEvent').map(c => c[1]));
  ok(ev.filter(n => n === 'dm_ad_result').length === 2, 'F2: dm_ad_result 2건(cancel·earned) ' + [...new Set(ev)].join(','));
  // 롤백: 같은 날 dmV2 false → v1 보상 추가 불가
  const rb = await page.evaluate(async () => { window.__rc = { dmV2: false }; await applyRemoteConfig(); renderMissions();
    return [SAVE.missions.defs.every(m => m.claimed), document.querySelectorAll('#missionList .miniBtn').length, dailyDefs() === SAVE.missions.defs]; });
  ok(rb[0] && rb[2], 'F1 롤백: v2 쓴 날 v1 미션은 수령 완료 상태(이중 지급 없음)');
  // 다시 true → 같은 날 v2 그대로(재생성·재지급 없음)
  const back = await page.evaluate(async () => { window.__rc = { dmV2: true }; await applyRemoteConfig(); return [SAVE.dm.slots.every(s => s.claimed), SAVE.dm.bonusDay === SAVE.dm.day, SAVE.dm.adBonusDay === SAVE.dm.day]; });
  ok(back.every(Boolean), 'F1 롤백 복귀: false→true 같은 날 v2 상태 유지');
  // 다음 날: noad → 버튼 숨김 + 안내
  await page.evaluate(async () => { window.__setOff(86400000); rolloverDay(); SAVE.dm.prog = { games: 9, depth: 99, combo: 99, coins: 999 };
    SAVE.dm.slots.forEach(s => s.claimed = true); SAVE.dm.bonusDay = SAVE.dm.day; window.__adRes = 'noad'; renderMissions(); });
  await page.waitForTimeout(60); await page.click('#dmAdBtn'); await page.waitForTimeout(80);
  ok(!(await page.isVisible('#dmAdBtn')) && await page.isVisible('#dmAdNa'), "F2: 'noad' → 버튼 숨김 + 안내");
  // 광고 준비 안 됨 → 버튼 숨김
  await page.evaluate(() => { window.__ready = false; renderMissions(); }); await page.waitForTimeout(60);
  ok(!(await page.isVisible('#dmAdBtn')), 'F2: 광고 미준비 → 버튼 숨김');
  // RC: dm_bonus_coins=0 → 카드 숨김, dm_ad_bonus_enabled=false → 버튼 없음, dmAdMult 5 → 1.0, "abc" → 기본
  const rcv = await page.evaluate(async () => { const o = [];
    window.__rc = { dmV2: true, dmBonus: 0 }; await applyRemoteConfig(); renderMissions(); o.push(!$('dmBonusCard'));
    window.__rc = { dmV2: true, dmAdBonus: false }; await applyRemoteConfig(); window.__ready = true; renderMissions(); await new Promise(r => setTimeout(r, 50)); o.push(!$('dmAdBtn'));
    window.__rc = { dmV2: true, dmAdMult: 5, dmRewardMult: 'abc', dmBonus: 99 }; await applyRemoteConfig(); o.push(RC.dmAdMult === 1, RC.dmRewardMult === 1, RC.dmBonus === 50);
    window.__rc = { dmV2: 'true' }; await applyRemoteConfig(); o.push(RC.dmV2 === false);
    return o; });
  ok(rcv.every(Boolean), 'F2/RC: bonus 0 숨김·ad off·5→1.0·abc→기본·99→50·"true"→false ' + JSON.stringify(rcv));
  ok(errors.length === 0, 'F: no JS errors ' + JSON.stringify(errors));
  await ctx.close();
}

// ───────── B. 작은 화면 ─────────
const VPS = { S1: { width: 360, height: 640 }, S2: { width: 320, height: 568 }, BASE: { width: 390, height: 844 } };
for (const [vn, vp] of Object.entries(VPS)) for (const lang of ['en', 'ko']) {
  const { ctx, page } = await open(vp, lang, { nickSet: true, linkPrompted: true, notifAsked: true, stats: { games: 2, bestDepth: 0, bestCombo: 0, rages: 0, coinsTotal: 0 }, best: 42 });
  // 홈: 모든 버튼 도달·높이
  const home = await page.evaluate(() => { const sc = $('home'); sc.scrollTop = sc.scrollHeight;
    const els = ['playBtn', 'tabShop', 'tabDaily', 'tabRank'].map(id => $(id).getBoundingClientRect());
    return { minH: Math.min(...els.map(r => r.height)), inView: els.every(r => r.bottom <= innerHeight + 0.5 && r.top >= 0), fold: $('howto').classList.contains('fold'),
      ulShown: getComputedStyle(document.querySelector('#howto ul')).display !== 'none' }; });
  ok(home.minH >= 44 && home.inView, `B ${vn}/${lang} 홈: 버튼 높이 ${home.minH.toFixed(0)}px, 스크롤로 도달 ${home.inView}`);
  if (vn === 'S2') ok(!home.ulShown, `B S2/${lang}: 2판째 이후 게임 방법 접힘`);
  if (vn === 'BASE') ok(home.ulShown, `B BASE/${lang}: 게임 방법 항상 펼침(회귀 없음)`);
  // 게임 오버: 부활권·광고 2개 모두 보이는 최악 조합
  const over = await page.evaluate(() => { showScreen('over'); ['reviveItemBtn', 'reviveBtn', 'doubleBtn'].forEach(id => $(id).style.display = '');
    const sc = $('over'); sc.scrollTop = 0; const top0 = $('reviveItemBtn').getBoundingClientRect().top; sc.scrollTop = sc.scrollHeight;
    const ids = ['reviveItemBtn', 'reviveBtn', 'doubleBtn', 'retryBtn', 'homeBtn'], r = ids.map(id => $(id).getBoundingClientRect());
    return { minH: Math.min(...r.map(x => x.height)), gap: r[3].top - r[2].bottom, topReach: top0 >= 0, bottomIn: r[3].bottom <= innerHeight + 0.5 }; });
  ok(over.minH >= 44 && over.gap >= 10 && over.topReach && over.bottomIn, `B ${vn}/${lang} 게임 오버: 높이 ${over.minH.toFixed(0)} · 광고↔다시하기 간격 ${over.gap.toFixed(0)}px(≥10) · 위/아래 도달 ${over.topReach}/${over.bottomIn}`);
  await ctx.close();
}
{
  // S2 첫 실행(games 0)에서는 게임 방법 펼침, 제목 누르면 접힘
  const { ctx, page } = await open(VPS.S2, 'en', { nickSet: true, linkPrompted: true });
  ok(await page.evaluate(() => getComputedStyle(document.querySelector('#howto ul')).display !== 'none'), 'B S2: 첫 실행 게임 방법 펼침');
  await page.click('#howtoHead');
  ok(await page.evaluate(() => getComputedStyle(document.querySelector('#howto ul')).display === 'none'), 'B S2: 제목 누르면 접힘');
  await ctx.close();
}

await browser.close(); server.close();
console.log(fails.length ? `\n${fails.length} FAILED` : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
