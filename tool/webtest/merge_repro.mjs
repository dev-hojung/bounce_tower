// #155 클라우드 병합 재현 시나리오(R1~R3) — 지정한 index.html의 병합 코드를 잘라 node로 실행한다.
// 수정 전/후 비교용: 같은 시나리오를 어떤 버전의 index.html에도 돌릴 수 있게, 그 버전에 있는 API를 골라 쓴다.
//   node tool/webtest/merge_repro.mjs assets/www/index.html
//   git show HEAD:assets/www/index.html > /tmp/old.html && node tool/webtest/merge_repro.mjs /tmp/old.html
// 종료 코드: 모두 통과 0, 하나라도 실패 1.
import fs from 'fs'; import vm from 'vm';

const file = process.argv[2];
if (!file) { console.error('usage: node merge_repro.mjs <index.html>'); process.exit(2); }
const html = fs.readFileSync(file, 'utf8');

function cut(startMark, endMark) {
  const i = html.indexOf(startMark); if (i < 0) return '';
  const j = html.indexOf(endMark, i); return html.substring(i, j < 0 ? undefined : j + endMark.length);
}
let code = '';
const b = html.indexOf('// #154-LEDGER-BEGIN'), e = html.indexOf('// #154-LEDGER-END');
if (b >= 0 && e > b) code += html.substring(b, e) + '\n';
code += cut('function _maxNum(', '\n') + cut('function _unionArr(', '\n') + cut('function mergeCloud(', '\n}\n');
code += `
const has = n => typeof globalThis[n] === 'function' || (function () { try { return typeof eval(n) === 'function'; } catch (_) { return false; } })();
const DEV = 'dA';
function init(s) {
  s.best = s.best || 0; s.ownedSkins = s.ownedSkins || ['classic']; s.ownedTrails = []; s.ownedThemes = [];
  s.items = s.items || { revive: 0, booster: 0, shield: 0 }; s.boosterRuns = s.boosterRuns || 0;
  s.stats = {}; s.achvClaimed = {}; s.season = { id: 'S1', best: 0 };
  if (has('ledgerInit')) ledgerInit(s);
  if (has('itemLedgerInit')) itemLedgerInit(s);
  return s;
}
function earn(s, n) { if (has('ledgerAdd')) ledgerAdd(s, DEV, n); else s.coins += n; }
function grant(s, k, n) { if (has('itemAdd')) itemAdd(s, DEV, k, n); else if (k === 'booster') s.boosterRuns += n; else s.items[k] += n; }
function buy(s, n) { if (has('ledgerSpend')) return ledgerSpend(s, DEV, n); if (s.coins < n) return false; s.coins -= n; return true; }
function use(s, k) { if (has('itemUse')) return itemUse(s, DEV, k); const v = k === 'booster' ? s.boosterRuns : s.items[k];
  if (!(v > 0)) return false; if (k === 'booster') s.boosterRuns--; else s.items[k]--; return true; }
const clone = o => JSON.parse(JSON.stringify(o));
const res = [];
function check(id, name, got, want) { res.push({ id, name, got, want, pass: JSON.stringify(got) === JSON.stringify(want) }); }

// R1 구매 직후 종료: 로컬=클라우드 1,600 → 1,500 구매 → 백업 전 종료 → 재실행 병합
{ SAVE = init({ coins: 0 }); earn(SAVE, 1600); const cloud = clone(SAVE);
  buy(SAVE, 1500); SAVE.ownedSkins.push('master_bg'); SAVE = init(clone(SAVE)); mergeCloud(cloud);
  check('R1', '구매 직후 앱 종료 → 재실행', { coins: SAVE.coins, owned: SAVE.ownedSkins.includes('master_bg') }, { coins: 100, owned: true }); }
// R2 첫 동기화 전(오프라인) 구매: 클라우드에는 구매 전 1,600
{ const cloud = (() => { SAVE = init({ coins: 0 }); earn(SAVE, 1600); return clone(SAVE); })();
  SAVE = init(clone(cloud)); buy(SAVE, 1500); mergeCloud(cloud);
  check('R2', '첫 동기화 전 구매 → 온라인 재실행', SAVE.coins, 100); }
// R3 소모품 사용 후 종료: 부활권 2(동기화됨) → 1개 사용 → 백업 전 종료 → 재실행
{ SAVE = init({ coins: 0 }); grant(SAVE, 'revive', 2); grant(SAVE, 'shield', 1); grant(SAVE, 'booster', 3);
  const cloud = clone(SAVE);
  use(SAVE, 'revive'); use(SAVE, 'shield'); use(SAVE, 'booster');
  SAVE = init(clone(SAVE)); mergeCloud(cloud);
  check('R3', '소모품 사용 후 앱 종료 → 재실행', { revive: SAVE.items.revive, shield: SAVE.items.shield, boosterRuns: SAVE.boosterRuns },
        { revive: 1, shield: 0, boosterRuns: 2 }); }
JSON.stringify(res);
`;
let out;
try { out = JSON.parse(vm.runInNewContext('var SAVE;\n' + code, {})); }
catch (err) { console.error('실행 실패:', err.message); process.exit(1); }
let fail = 0;
for (const r of out) { if (!r.pass) fail++;
  console.log(`${r.pass ? 'PASS' : 'FAIL'} ${r.id} ${r.name}  결과=${JSON.stringify(r.got)} 기대=${JSON.stringify(r.want)}`); }
console.log(`Tests: ${out.length - fail} passed, ${fail} failed, ${out.length} total`);
process.exit(fail ? 1 : 0);
