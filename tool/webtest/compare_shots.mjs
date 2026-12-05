// #164 (#155 QA 중간) — 기준 빌드(원장 도입 전) vs 수정 후 빌드 화면 비교 캡처 + 광고 호출 회귀.
//  4화면(상점 아이템 탭·미션·출석·게임오버) × EN/KO × base/after = 16장을 같은 뷰포트(360×800, DPR 1)로 찍는다.
//  두 빌드에 같은 구 버전 형식 세이브(코인 1,234·부활 2·보호막 1·부스터 5판·출석 3일차·같은 미션 진행도)와
//  같은 날짜(고정 시계)·같은 Math.random 시드를 넣는다. 화면 비교는 WebGL 배경을 숨긴 UI 레이어로 픽셀·DOM을 대조한다.
//  광고 회귀: 목 브리지로 홈 → 판 시작 → 게임 오버 → 다시 하기를 돌려 광고 관련 브리지 호출을 게임 상태와 함께 센다.
//   cd tool/webtest && node compare_shots.mjs <base index.html> <after index.html> <출력 폴더>
// 종료 코드: 비교 이상 없음 0, 차이·실패 1.
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const [baseSrc, afterSrc, outArg] = process.argv.slice(2);
if (!baseSrc || !afterSrc || !outArg) { console.error('usage: node compare_shots.mjs <base.html> <after.html> <outdir>'); process.exit(2); }
const out = path.resolve(outArg); fs.mkdirSync(path.join(out, 'ui_only'), { recursive: true });
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-compare-'));
for (const [n, s] of [['base', baseSrc], ['after', afterSrc]]) {
  fs.mkdirSync(path.join(root, n));
  fs.writeFileSync(path.join(root, n, 'index.html'), fs.readFileSync(path.resolve(s), 'utf8'));
  fs.symlinkSync(path.join(www, 'vendor'), path.join(root, n, 'vendor'));
}
const PORT = 8095;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });

// 고정 날짜(로컬 2026-12-06 12:00). index.html의 todayStr/weekStr 식과 같게 계산.
const NOW = new Date(2026, 11, 6, 12, 0, 0);
const ds = d => d.getFullYear() + '-' + (d.getMonth() + 1) + '-' + d.getDate();
const TODAY = ds(NOW), YDAY = ds(new Date(2026, 11, 5, 12));
const WEEK = (() => { const d = NOW; const jan1 = new Date(d.getFullYear(), 0, 1);
  return d.getFullYear() + '-W' + Math.ceil((((d - jan1) / 86400000) + jan1.getDay() + 1) / 7); })();
const SEED = { coins: 1234, best: 87, nickname: 'Tester', nickSet: true, linkPrompted: true, notifAsked: true,
  items: { revive: 2, shield: 1, booster: 0 }, boosterRuns: 5,
  daily: { last: YDAY, streak: 3 },
  missions: { date: TODAY, defs: [{ type: 'combo', target: 8, reward: 40, claimed: false },
    { type: 'depth', target: 40, reward: 50, claimed: false }, { type: 'coins', target: 80, reward: 35, claimed: false }],
    prog: { combo: 5, depth: 40, coins: 20 } },
  weekly: { week: WEEK, defs: [{ type: 'games', target: 10, reward: 50, claimed: false },
    { type: 'depth', target: 120, reward: 100, claimed: false }, { type: 'coins', target: 500, reward: 100, claimed: false }],
    prog: { games: 4, depth: 60, coins: 150 } },
  stats: { games: 12, bestDepth: 60, bestCombo: 9, rages: 2, coinsTotal: 900 }, achvClaimed: {} };

async function newPage(build, lang, extraInit) {
  const ctx = await browser.newContext({ viewport: { width: 360, height: 800 }, deviceScaleFactor: 1, locale: lang === 'ko' ? 'ko-KR' : 'en-US' });
  await ctx.clock.setFixedTime(NOW);
  await ctx.addInitScript(([seed]) => {
    // 같은 무작위 시드(타워 배치·닉네임 등). crypto는 건드리지 않는다.
    let a = 42; Math.random = () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a);
      t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
    if (sessionStorage.getItem('seeded')) return; sessionStorage.setItem('seeded', '1');
    localStorage.setItem('bt_save_v2', JSON.stringify(seed));
  }, [SEED]);
  if (extraInit) await ctx.addInitScript(extraInit);
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', e => errors.push(e.message));
  await page.goto(`http://localhost:${PORT}/${build}/index.html?lang=${lang}`);
  await page.waitForTimeout(1500);
  return { ctx, page, errors };
}

// 화면 DOM 요약: 보이는 문구 + 버튼·칩·탭·카드 위치(여백 비교)
const domInfo = (page, sel) => page.evaluate(sel => {
  const el = document.querySelector(sel);
  const vis = e => { const r = e.getBoundingClientRect(); const cs = getComputedStyle(e);
    return r.width > 0 && r.height > 0 && cs.visibility !== 'hidden' && cs.display !== 'none'; };
  const rects = [...el.querySelectorAll('button, .btn, .chip, .shoptab, .tab, .day, .card, .mrow, .msec, .streak')]
    .filter(vis).map(e => { const r = e.getBoundingClientRect();
      return [e.id || e.className, Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)]; });
  return { text: el.innerText.replace(/\s+/g, ' ').trim(), rects };
}, sel);
const uiOnly = async (page, file) => {
  await page.evaluate(() => { document.querySelectorAll('canvas').forEach(c => c.style.visibility = 'hidden'); });
  const b = await page.screenshot({ path: file });
  await page.evaluate(() => { document.querySelectorAll('canvas').forEach(c => c.style.visibility = ''); });
  return b;
};

const SCREENS = ['shop', 'missions', 'daily', 'gameover'];
async function capture(build, lang) {
  const { ctx, page, errors } = await newPage(build, lang);
  const r = {};
  const shot = async (name, sel) => {
    const f = `${name}_${lang}_${build}.png`;
    await page.screenshot({ path: path.join(out, f) });
    const ui = await uiOnly(page, path.join(out, 'ui_only', f));
    r[name] = { file: f, ui: ui.toString('base64'), dom: await domInfo(page, sel) };
  };
  // 상점 → 아이템 탭을 실제로 클릭
  await page.click('#tabShop'); await page.waitForTimeout(300);
  await page.click('#shop .shoptab[data-cat="item"]'); await page.waitForTimeout(400);
  await shot('shop', '#shop');
  r.shopState = await page.evaluate(() => ({ coins: SAVE.coins, revive: SAVE.items.revive, shield: SAVE.items.shield, booster: SAVE.boosterRuns }));
  await page.click('#shopClose'); await page.waitForTimeout(300);
  // 출석(받기 전, 4일차 칸)
  await page.click('#tabDaily'); await page.waitForTimeout(400);
  await shot('daily', '#daily');
  // 미션: 완료된 일일 미션(깊이 40/40) 보상 받기 → 코인 +50 표시·받은 상태
  const claimBtns = await page.$$('#missionList button:not([disabled])');
  if (claimBtns.length) { await claimBtns[0].click(); }
  await page.waitForTimeout(3000);   // 토스트가 사라질 때까지
  await shot('missions', '#daily');
  r.missionCoins = await page.evaluate(() => SAVE.coins);
  await page.click('#dailyClose'); await page.waitForTimeout(300);
  // 게임 오버(부활권 2개 보유)
  await page.click('#playBtn'); await page.waitForTimeout(700);
  // 0.7초 실시간 플레이 중 공이 링을 통과하면 점수가 0/1로 갈리므로(물리 타이밍, 빌드 차이 아님) 점수를 고정한다.
  await page.evaluate(() => { score = 0; gameOver(); }); await page.waitForTimeout(1200);
  await shot('gameover', '#over');
  r.errors = errors;
  await ctx.close();
  return r;
}

// 두 PNG(같은 크기)의 픽셀 차이 비율(채널 차이 > 16인 픽셀 / 전체). 브라우저 캔버스로 디코드.
const diffPage = await (await browser.newContext()).newPage();
const pixelDiff = (a, b) => diffPage.evaluate(async ([a, b]) => {
  const load = s => new Promise(res => { const i = new Image(); i.onload = () => res(i); i.src = 'data:image/png;base64,' + s; });
  const [ia, ib] = await Promise.all([load(a), load(b)]);
  if (ia.width !== ib.width || ia.height !== ib.height) return { size: [ia.width, ia.height, ib.width, ib.height], ratio: 1 };
  const px = i => { const c = document.createElement('canvas'); c.width = i.width; c.height = i.height;
    const g = c.getContext('2d'); g.drawImage(i, 0, 0); return g.getImageData(0, 0, i.width, i.height).data; };
  const da = px(ia), db = px(ib); let n = 0;
  for (let k = 0; k < da.length; k += 4) if (Math.abs(da[k] - db[k]) > 16 || Math.abs(da[k + 1] - db[k + 1]) > 16 || Math.abs(da[k + 2] - db[k + 2]) > 16) n++;
  return { size: [ia.width, ia.height], ratio: n / (da.length / 4) };
}, [a, b]);

const rows = [];
for (const lang of ['en', 'ko']) {
  const base = await capture('base', lang), after = await capture('after', lang);
  ok(base.errors.length === 0 && after.errors.length === 0, `[${lang}] 스크립트 예외 0건: ` + JSON.stringify([base.errors, after.errors]));
  ok(JSON.stringify(base.shopState) === JSON.stringify(after.shopState), `[${lang}] 상점 시점 수량 동일: ` + JSON.stringify([base.shopState, after.shopState]));
  ok(base.missionCoins === 1284 && after.missionCoins === 1284, `[${lang}] 미션 보상 후 코인 1,234+50=1,284: ` + JSON.stringify([base.missionCoins, after.missionCoins]));
  for (const s of SCREENS) {
    const d = await pixelDiff(base[s].ui, after[s].ui);
    const textSame = base[s].dom.text === after[s].dom.text;
    const rectSame = JSON.stringify(base[s].dom.rects) === JSON.stringify(after[s].dom.rects);
    rows.push({ screen: s, lang, size: d.size.join('×'), uiPixelDiff: +(d.ratio * 100).toFixed(3), textSame, rectSame,
      rects: base[s].dom.rects.length, base: base[s].file, after: after[s].file,
      ...(textSame ? {} : { textBase: base[s].dom.text, textAfter: after[s].dom.text }) });
    ok(d.size[0] === 360 && d.size[1] === 800, `[${lang}] ${s} 360×800`);
    ok(textSame, `[${lang}] ${s} 문구·수량 표시 동일`);
    ok(rectSame, `[${lang}] ${s} 버튼·칩·탭 위치·크기 동일(${base[s].dom.rects.length}개)`);
    ok(d.ratio === 0, `[${lang}] ${s} UI 레이어 픽셀 차이 ${(d.ratio * 100).toFixed(3)}%`);
  }
}

// ── 광고 회귀: 목 브리지(광고 준비됨). 호출마다 당시 게임 상태(state)를 함께 기록 ──
const bridge = () => {
  window.__adCalls = [];
  window.flutter_inappwebview = { callHandler: async function (name) {
    let st = null; try { st = state; } catch (e) {}
    if (['showInterstitial', 'showRewarded', 'isRewardedReady'].includes(name)) window.__adCalls.push([name, st]);
    await new Promise(r => setTimeout(r, 20));
    switch (name) {
      case 'getAccountState': return { enabled: true, uid: 'A', linked: false, isAnonymous: true, providers: [] };
      case 'isRewardedReady': return true;
      case 'showInterstitial': return true;
      case 'showRewarded': return true;
      default: return null;
    }
  } };
};
const adRows = [];
for (const build of ['base', 'after']) {
  const { ctx, page, errors } = await newPage(build, 'en', bridge);
  // stats.games 12 > 첫 3판 보호, runsSinceAd 강제 → 이번 다시 하기에서 전면 1회 조건 충족
  await page.evaluate(() => { SAVE.runsSinceAd = 5; });
  const marks = {};
  await page.click('#playBtn'); await page.waitForTimeout(1500);
  marks.playing = await page.evaluate(() => window.__adCalls.length);
  await page.evaluate(() => gameOver()); await page.waitForTimeout(1200);
  await page.click('#retryBtn'); await page.waitForTimeout(1500);   // 정산 → 전면(닫힌 뒤) → 새 판
  await page.waitForTimeout(1500);
  const calls = await page.evaluate(() => window.__adCalls);
  const cnt = n => calls.filter(c => c[0] === n).length;
  adRows.push({ build, interstitial: cnt('showInterstitial'), rewarded: cnt('showRewarded'), rewardedReady: cnt('isRewardedReady'),
    duringPlay: calls.filter(c => c[1] === 'playing').length, beforeGameOver: marks.playing, calls, errors });
  await ctx.close();
}
const [ab, aa] = adRows;
ok(ab.duringPlay === 0 && aa.duringPlay === 0 && ab.beforeGameOver === 0 && aa.beforeGameOver === 0, '게임 진행 중 광고 호출 0건(두 빌드)');
ok(aa.interstitial <= ab.interstitial && aa.rewarded <= ab.rewarded && aa.rewardedReady <= ab.rewardedReady,
  '수정 후 광고 호출 수 ≤ 기준: ' + JSON.stringify(adRows.map(r => [r.build, r.interstitial, r.rewarded, r.rewardedReady])));
ok(adRows.every(r => r.errors.length === 0), '광고 시나리오 예외 0건');

fs.writeFileSync(path.join(out, 'compare.json'), JSON.stringify({ now: NOW.toString(), seed: SEED, screens: rows,
  ads: adRows.map(({ errors, ...r }) => r) }, null, 2));
console.table(rows.map(({ textBase, textAfter, ...r }) => r));
console.table(adRows.map(({ calls, errors, ...r }) => r));
console.log('out: ' + out);
await browser.close(); server.close();
console.log(fails.length ? '\nFAILED ' + fails.length : '\nALL PASSED');
process.exit(fails.length ? 1 : 0);
