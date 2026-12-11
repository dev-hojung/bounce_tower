// #338 웹 회귀 — 목 브리지 + 헤드리스 Chrome.
//  P  dm_variant 사용자 속성: RC false→true→true→false 순서에서 setUserProp 호출이 값이 바뀔 때만(v1, v2, v1) 발생
//  S  상점 퍼널: shop_open 1건{balance}, 코인 부족 구매 시 shop_buy_fail 1건(스킨·트레일·테마·소모품) + 잔액·보유 불변,
//     구매 성공 시 shop_buy만(shop_buy_fail 없음), 시즌 잠김 스킨은 shop_buy_fail 없음
//  B  브라우저(브리지 없음)에서는 새 계측이 no-op, JS 오류 없음
//  C  기존 세이브(#154 이전 형식 포함) 로드 시 잔액·보유품 보존
//   cd tool/webtest && node v338_flow.mjs        종료 코드: 모두 통과 0, 실패 1
import { chromium } from 'playwright-core';
import http from 'http'; import fs from 'fs'; import path from 'path'; import os from 'os';
const here = path.dirname(new URL(import.meta.url).pathname);
const www = path.resolve(here, '../../assets/www');
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'bt-v338-'));
const html = fs.readFileSync(path.join(www, 'index.html'), 'utf8');
const inject = `<script>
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
fs.mkdirSync(path.join(root, 'plain'));
fs.writeFileSync(path.join(root, 'index.html'), html.replace('<head>', '<head>' + inject));
fs.writeFileSync(path.join(root, 'plain', 'index.html'), html);
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'vendor'));
fs.symlinkSync(path.join(www, 'vendor'), path.join(root, 'plain', 'vendor'));
const PORT = 8098;
const server = http.createServer((req, res) => {
  const f = path.join(root, decodeURIComponent(req.url.split('?')[0]));
  fs.readFile(f, (e, b) => { if (e) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': f.endsWith('.html') ? 'text/html' : 'application/javascript' }); res.end(b); });
}).listen(PORT);
const fails = []; const ok = (c, m) => { console.log((c ? 'PASS ' : 'FAIL ') + m); if (!c) fails.push(m); };
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader'] });

async function open(url, seed = null) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  const errors = []; page.on('pageerror', e => errors.push(e.message));
  if (seed) await page.addInitScript(s => { if (!localStorage.getItem('bt_seeded')) { localStorage.setItem('bt_save_v2', s); localStorage.setItem('bt_seeded', '1'); } }, JSON.stringify(seed));
  await page.goto(`http://localhost:${PORT}${url}`); await page.waitForTimeout(1400);
  if (await page.isVisible('#nickmodal')) { await page.click('#nickSkip'); await page.waitForTimeout(100); }
  return { ctx, page, errors };
}
const props = page => page.evaluate(() => window.__calls.filter(c => c[0] === 'setUserProp').map(c => c[1] + '=' + c[2]));
const evs = (page, n) => page.evaluate(n => window.__calls.filter(c => c[0] === 'logEvent' && c[1] === n).map(c => c[2]), n);

// ───────── P. dm_variant ─────────
{
  const { ctx, page, errors } = await open('/index.html?lang=en');
  const p0 = await props(page);
  ok(p0.length === 1 && p0[0] === 'dm_variant=v1', 'P: 시작(RC 기본 false) → dm_variant=v1 1회 ' + JSON.stringify(p0));
  await page.evaluate(async () => { window.__rc = {}; await applyRemoteConfig(); });
  ok((await props(page)).length === 1, 'P: 같은 값(v1) 재적용 → 재전송 없음');
  await page.evaluate(async () => { window.__rc = { dmV2: true }; await applyRemoteConfig(); });
  await page.evaluate(async () => { window.__rc = { dmV2: true }; await applyRemoteConfig(); });
  const p1 = await props(page);
  ok(JSON.stringify(p1) === JSON.stringify(['dm_variant=v1', 'dm_variant=v2']), 'P: false→true→true → v1, v2 각 1회 ' + JSON.stringify(p1));
  await page.evaluate(async () => { window.__rc = { dmV2: false }; await applyRemoteConfig(); });
  const p2 = await props(page);
  ok(p2[p2.length - 1] === 'dm_variant=v1' && p2.length === 3, 'P: 롤백 true→false → v1 1회 ' + JSON.stringify(p2));
  await page.evaluate(async () => { window.__rc = { dmV2: 'true' }; await applyRemoteConfig(); });
  ok((await props(page)).length === 3, 'P: 잘못된 값 "true" → v2 아님, 재전송 없음');
  ok(errors.length === 0, 'P: no JS errors ' + JSON.stringify(errors));
  await ctx.close();
}

// ───────── S. 상점 퍼널 ─────────
{
  const { ctx, page, errors } = await open('/index.html?lang=en', { nickSet: true, linkPrompted: true, notifAsked: true });
  await page.evaluate(() => { window.__calls.length = 0; });
  await page.click('#tabShop'); await page.waitForTimeout(80);
  const so = await evs(page, 'shop_open');
  const bal0 = await page.evaluate(() => SAVE.coins);
  ok(so.length === 1 && so[0].balance === bal0, 'S: shop_open 1건 {balance} ' + JSON.stringify(so));
  // 잔액 0으로 만들고 각 종류 구매 시도
  const r = await page.evaluate(() => {
    const before = JSON.stringify([SAVE.coins, SAVE.ownedSkins, SAVE.ownedTrails, SAVE.ownedThemes, SAVE.items]);
    const sk = SKINS.find(s => s.price > SAVE.coins && !SAVE.ownedSkins.includes(s.id));
    const tr = TRAILS.find(s => s.price > SAVE.coins && !SAVE.ownedTrails.includes(s.id));
    const th = THEMES.find(s => s.price > SAVE.coins && !SAVE.ownedThemes.includes(s.id));
    const it = CONSUMABLES.find(s => s.price > SAVE.coins);
    onSkinTap(sk); onBuyEquip('trail', tr); onBuyEquip('theme', th); onBuyItem(it);
    const after = JSON.stringify([SAVE.coins, SAVE.ownedSkins, SAVE.ownedTrails, SAVE.ownedThemes, SAVE.items]);
    return { same: before === after, ids: [sk.id, tr.id, th.id, it.id], coins: SAVE.coins };
  });
  await page.waitForTimeout(60);
  const fl = await evs(page, 'shop_buy_fail');
  ok(r.same, 'S: 코인 부족 구매 4건 → 잔액·보유 불변');
  ok(fl.length === 4 && fl.map(f => f.kind).join(',') === 'skin,trail,theme,item', 'S: shop_buy_fail 4건 kind ' + fl.map(f => f.kind));
  ok(fl.every((f, i) => f.item === r.ids[i] && typeof f.price === 'number' && f.balance === r.coins && (f.tier === 'base' || f.tier === 'master')),
    'S: shop_buy_fail 파라미터 item·price·balance·tier ' + JSON.stringify(fl[0]));
  ok((await evs(page, 'shop_buy')).length === 0, 'S: 실패 시 shop_buy 없음');
  // 시즌 잠김 스킨 → 실패 이벤트 없음
  await page.evaluate(() => { window.__calls.length = 0; if (SEASON_SKINS.length) onSkinTap(SEASON_SKINS[0]); });
  await page.waitForTimeout(40);
  ok((await evs(page, 'shop_buy_fail')).length === 0, 'S: 시즌 잠김 스킨 → shop_buy_fail 없음');
  // 구매 성공 → shop_buy만
  const okBuy = await page.evaluate(() => { window.__calls.length = 0; addCoins(1000); const it = CONSUMABLES[0]; const b = SAVE.coins; onBuyItem(it); return b - SAVE.coins === it.price; });
  await page.waitForTimeout(40);
  const sb = await evs(page, 'shop_buy');
  ok(okBuy && sb.length === 1 && (await evs(page, 'shop_buy_fail')).length === 0, 'S: 구매 성공 → shop_buy 1건, shop_buy_fail 0건');
  // 회귀: 랭킹 tierOf(점수→배열)와 이름이 겹쳐 shop_buy.tier가 배열로 가던 문제(#154~) → shopTierOf로 분리
  const mt = await page.evaluate(() => { window.__calls.length = 0; addCoins(2000); const m = SKINS.find(s => s.master && !SAVE.ownedSkins.includes(s.id)); onSkinTap(m); return m.id; });
  await page.waitForTimeout(40);
  const sb2 = await evs(page, 'shop_buy');
  ok(sb[0].tier === 'base' && sb2.length === 1 && sb2[0].item === mt && sb2[0].tier === 'master', 'S: shop_buy.tier 문자열 base/master ' + JSON.stringify([sb[0].tier, sb2[0] && sb2[0].tier]));
  ok(errors.length === 0, 'S: no JS errors ' + JSON.stringify(errors));
  await ctx.close();
}

// ───────── B. 브라우저(브리지 없음) ─────────
{
  const { ctx, page, errors } = await open('/plain/index.html?lang=ko');
  const b = await page.evaluate(async () => { syncDmVariant(); $('tabShop').click(); onBuyItem(CONSUMABLES[0]); await applyRemoteConfig(); return typeof _dmVariantSent; });
  ok(b === 'object', 'B: 브리지 없으면 setUserProp 미전송(_dmVariantSent null)');
  ok(errors.length === 0, 'B: no JS errors ' + JSON.stringify(errors));
  await ctx.close();
}

// ───────── C. 기존 세이브 보존 ─────────
{
  // #154 이전 형식(원장 없음, coins만) + 보유품·소모품·출석
  const legacy = { nickSet: true, linkPrompted: true, notifAsked: true, coins: 777, best: 88, ownedSkins: ['classic', 'neon'], equipped: 'neon',
    ownedTrails: ['none'], ownedThemes: ['aurora', 'sunset'], equippedTheme: 'sunset', items: { revive: 2, shield: 1 },
    stats: { games: 12, bestDepth: 40, bestCombo: 9, rages: 3, coinsTotal: 900 } };
  const { ctx, page, errors } = await open('/index.html?lang=en', legacy);
  const s = await page.evaluate(() => ({ coins: SAVE.coins, best: SAVE.best, skins: SAVE.ownedSkins, eq: SAVE.equipped, themes: SAVE.ownedThemes,
    eqt: SAVE.equippedTheme, legacy: SAVE.coinLedger && SAVE.coinLedger.earned && SAVE.coinLedger.earned.legacy, games: SAVE.stats.games }));
  ok(s.coins === 777 && s.legacy === 777, 'C: #154 이전 세이브 잔액 777 → legacy 777 ' + JSON.stringify([s.coins, s.legacy]));
  ok(s.best === 88 && s.skins.includes('neon') && s.eq === 'neon' && s.themes.includes('sunset') && s.eqt === 'sunset' && s.games === 12,
    'C: 최고점·보유/장착 스킨·테마·통계 보존');
  ok(errors.length === 0, 'C: no JS errors ' + JSON.stringify(errors));
  await ctx.close();
}

await browser.close(); server.close();
console.log(fails.length ? `\n${fails.length} FAIL` : '\nALL PASS');
process.exit(fails.length ? 1 : 0);
