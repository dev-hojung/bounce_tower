// #154 QA 높음 — 클라우드 병합 코인 복구·중복 구매 방지(코인 원장) 검사.
// #155 — 소모품 원장(itemLedger)·재현 시나리오 R1~R11 추가(R12는 economy/웹 테스트).
// index.html의 `// #154-LEDGER-BEGIN` ~ `// #154-LEDGER-END` 블록(순수 함수)을 잘라
// node로 실제 실행해 시나리오를 검증한다. node가 없는 환경에서는 동작 검사만 건너뛰고
// 배선(문자열) 검사는 항상 돈다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _scenarios = r'''
const out = {};
const fresh = () => ({});
const clone = o => JSON.parse(JSON.stringify(o));

// 1) 구 버전 데이터 이관: 잔액 → legacy, 잔액 동일
{ const s = { coins: 840 }; ledgerInit(s);
  out.migrate = { coins: s.coins, legacy: s.coinLedger.earned.legacy, spent: Object.keys(s.coinLedger.spent).length }; }

// 2) 새 설치(데이터 없음)
{ const s = fresh(); ledgerInit(s); out.freshCoins = s.coins; }

// 3) 오프라인/첫 동기화 전 구매 → 다음 실행 병합 시 코인이 되살아나지 않음
{ const local = { coins: 0 }; ledgerInit(local);
  ledgerAdd(local, 'dA', 1500);
  const cloud = clone(local);              // 구매 전 마지막 클라우드 백업
  const ok = ledgerSpend(local, 'dA', 1500); // 오프라인 구매(클라우드 미반영)
  ledgerMerge(local, cloud);               // 다음 실행 때 pull+merge
  out.offline = { ok, coins: local.coins }; }

// 4) 두 기기 동시 구매: 둘 다 차감이 남는다(중복 구매 불가)
{ const base = { coins: 0 }; ledgerInit(base); ledgerAdd(base, 'dA', 2000);
  const a = clone(base), b = clone(base);
  ledgerSpend(a, 'dA', 1500);      // 기기 A: MASTER 배경
  ledgerSpend(b, 'dB', 1200);      // 기기 B: MASTER 꼬리 (같은 2000에서)
  const cloud = clone(a);          // A가 먼저 올림
  ledgerMerge(b, cloud);           // B가 병합
  ledgerMerge(a, clone(b));        // A가 다시 병합
  out.concurrent = { a: a.coins, b: b.coins, spentTotal: 2700 }; }

// 5) 두 기기에서 각각 번 코인은 모두 합산
{ const base = { coins: 0 }; ledgerInit(base);
  const a = clone(base), b = clone(base);
  ledgerAdd(a, 'dA', 100); ledgerAdd(b, 'dB', 50);
  ledgerMerge(a, clone(b)); out.earnBoth = a.coins; }

// 6) 같은 데이터를 여러 번 병합해도 불변(멱등)
{ const s = { coins: 0 }; ledgerInit(s); ledgerAdd(s, 'dA', 300); ledgerSpend(s, 'dA', 120);
  const c = clone(s); ledgerMerge(s, c); ledgerMerge(s, c); out.idempotent = s.coins; }

// 7) 원장 없는 구 버전 클라우드: c.coins를 legacy로 max 병합(두 배가 되지 않음)
{ const s = { coins: 500 }; ledgerInit(s);   // 이 기기 이관
  ledgerSpend(s, 'dA', 300);
  ledgerMerge(s, { coins: 500 });            // 업데이트 전 백업(원장 없음)
  out.legacyCloud = s.coins;
  const n = fresh(); ledgerInit(n); ledgerMerge(n, { coins: 700 }); out.legacyRestore = n.coins; }

// 8) 두 기기가 같은 잔액으로 각각 이관해도 legacy는 두 배가 되지 않음
{ const a = { coins: 500 }, b = { coins: 500 }; ledgerInit(a); ledgerInit(b);
  ledgerMerge(a, clone(b)); out.dualMigrate = a.coins; }

// 9) 잔액 부족이면 아무것도 바뀌지 않음
{ const s = { coins: 0 }; ledgerInit(s); ledgerAdd(s, 'dA', 999);
  const before = JSON.stringify(s); const ok = ledgerSpend(s, 'dA', 1000);
  out.insufficient = { ok, same: before === JSON.stringify(s) }; }

// 10) 비정상 원장 값(음수·문자열·NaN)은 무시
{ const s = { coins: 9999, coinLedger: { earned: { dA: 100, dX: -50, dY: 'abc', dZ: NaN }, spent: { dA: '30' } } };
  ledgerInit(s); out.sanitize = s.coins;
  const t = { coins: 0 }; ledgerInit(t); ledgerAdd(t, 'dA', 10);
  ledgerMerge(t, { coinLedger: { earned: { dA: -1, evil: Infinity }, spent: null } }); out.sanitizeCloud = t.coins; }

// 11) 0·음수·소수 지급 처리
{ const s = { coins: 0 }; ledgerInit(s); ledgerAdd(s, 'dA', 0); ledgerAdd(s, 'dA', -5); ledgerAdd(s, 'dA', 2.9);
  out.addEdge = s.coins; }

// ───── #155 재현 시나리오 R1~R12 (PRD §4) ─────
const init = s => { ledgerInit(s); itemLedgerInit(s); return s; };
// R1 구매 직후 종료 / R2 첫 동기화 전 구매
{ const s = init({}); ledgerAdd(s, 'dA', 1600); const cloud = clone(s);
  ledgerSpend(s, 'dA', 1500); const r = init(clone(s)); ledgerMerge(r, cloud); itemLedgerMerge(r, cloud);
  out.R1 = r.coins;
  const l = init(clone(cloud)); ledgerSpend(l, 'dA', 1500); ledgerMerge(l, cloud); out.R2 = l.coins; }
// R3 소모품 사용 후 종료(부활권·보호막·부스터)
{ const s = init({}); itemAdd(s, 'dA', 'revive', 2); itemAdd(s, 'dA', 'shield', 1); itemAdd(s, 'dA', 'booster', 3);
  const cloud = clone(s);
  const u = [itemUse(s, 'dA', 'revive'), itemUse(s, 'dA', 'shield'), itemUse(s, 'dA', 'booster')];
  const r = init(clone(s)); itemLedgerMerge(r, cloud);
  out.R3 = { u, revive: r.items.revive, shield: r.items.shield, booster: r.boosterRuns }; }
// R4 두 기기 각자 획득(_base 1,000)
{ const base = init({ coins: 1000 }); const a = clone(base), b = clone(base);
  ledgerAdd(a, 'dA', 100); ledgerAdd(b, 'dB', 50);
  ledgerMerge(b, clone(a)); ledgerMerge(a, clone(b)); out.R4 = [a.coins, b.coins]; }
// R5 두 기기 번갈아 획득·사용 + 보유 목록 합집합(mergeCloud 수준은 웹 테스트, 여기선 원장)
{ const base = init({ coins: 1000 }); const a = clone(base), b = clone(base);
  ledgerAdd(a, 'dA', 300); ledgerSpend(a, 'dA', 200); ledgerAdd(b, 'dB', 100);
  ledgerMerge(b, clone(a)); ledgerMerge(a, clone(b)); out.R5 = [a.coins, b.coins]; }
// R6 두 기기 중복 사용 → 원래 잔액 음수, 표시 0, 구매 불가, 이후 +300 획득해도 표시 0
{ const base = init({ coins: 1000 }); const a = clone(base), b = clone(base);
  ledgerSpend(a, 'dA', 1000); ledgerSpend(b, 'dB', 1000); ledgerMerge(a, clone(b));
  const raw = () => _ledgerSum(a.coinLedger.earned) - _ledgerSum(a.coinLedger.spent);
  const r = { raw: raw(), shown: a.coins, canBuy: ledgerSpend(a, 'dA', 1) };
  ledgerAdd(a, 'dA', 300); r.rawAfter = raw(); r.shownAfter = a.coins; r.canBuyAfter = ledgerSpend(a, 'dA', 1);
  // 소모품도 같은 규칙: 두 기기가 마지막 부활권 1개를 각자 사용
  const ib = init({ items: { revive: 1 } }); const x = clone(ib), y = clone(ib);
  itemUse(x, 'dA', 'revive'); itemUse(y, 'dB', 'revive'); itemLedgerMerge(x, clone(y));
  r.itemShown = x.items.revive; r.itemUse = itemUse(x, 'dA', 'revive');
  out.R6 = r; }
// R7 구버전 이관(로컬만): items.booster 1개(출석 4일차) → 3판
{ const s = init({ coins: 800, items: { revive: 2, booster: 1, shield: 0 }, boosterRuns: 1 });
  out.R7 = { coins: s.coins, revive: s.items.revive, shield: s.items.shield, booster: s.boosterRuns, legacyItem: s.items.booster,
    base: s.itemLedger.booster.earned.legacy };
  // 다시 load(=init)해도 두 번 이관되지 않음
  const again = init(clone(s)); out.R7again = again.boosterRuns; }
// R8 구버전 이관(둘 다): 로컬 800, 클라우드 900 → 900, 이후 구매는 정상
{ const s = init({ coins: 800, items: { revive: 1 } });
  const cloud = { coins: 900, items: { revive: 3, booster: 0 }, boosterRuns: 2 };
  ledgerMerge(s, cloud); itemLedgerMerge(s, cloud);
  const after = clone(s); ledgerSpend(s, 'dA', 500); const r2 = init(clone(s)); ledgerMerge(r2, after);
  out.R8 = { coins: after.coins, revive: after.items.revive, booster: after.boosterRuns, afterBuy: r2.coins }; }
// R9 재설치 복원: 로컬 비어 있음, 새 기기 ID dN
{ const old = init({}); ledgerAdd(old, 'dA', 700); ledgerSpend(old, 'dA', 200); itemAdd(old, 'dA', 'booster', 3); itemUse(old, 'dA', 'booster');
  const n = init({}); ledgerMerge(n, clone(old)); itemLedgerMerge(n, clone(old));
  ledgerAdd(n, 'dN', 10);
  out.R9 = { coins: n.coins, booster: n.boosterRuns, dN: n.coinLedger.earned.dN, dA: n.coinLedger.earned.dA }; }
// R10 같은 문서 두 번 병합·순서 무관
{ const a = init({ coins: 300, items: { revive: 1 } }); ledgerAdd(a, 'dA', 50); itemUse(a, 'dA', 'revive');
  const b = init({ coins: 300 }); ledgerSpend(b, 'dB', 100); itemAdd(b, 'dB', 'shield', 2);
  const ab = clone(a); ledgerMerge(ab, clone(b)); itemLedgerMerge(ab, clone(b));
  const ab2 = clone(ab); ledgerMerge(ab2, clone(b)); itemLedgerMerge(ab2, clone(b)); ledgerMerge(ab2, clone(ab)); itemLedgerMerge(ab2, clone(ab));
  const ba = clone(b); ledgerMerge(ba, clone(a)); itemLedgerMerge(ba, clone(a));
  const key = s => JSON.stringify([s.coins, s.items.revive, s.items.shield, s.boosterRuns]);
  out.R10 = { ab: key(ab), ab2: key(ab2), ba: key(ba) }; }
// R11 잘못된 클라우드 값 → 예외 없이 0 처리
{ const s = init({}); itemAdd(s, 'dA', 'revive', 1); ledgerAdd(s, 'dA', 10);
  let err = null;
  try {
    for (const c of [null, 5, 'x', [], { itemLedger: 7 }, { itemLedger: { revive: [-5, 'a'] } },
                     { itemLedger: { revive: { earned: { x: -5, y: 'a', z: NaN, w: Infinity }, spent: 3 }, shield: null } },
                     { itemLedger: { revive: { earned: JSON.parse('{"__proto__": 99}') } } },
                     { coinLedger: { earned: [5, 6], spent: 'q' } }]) {
      ledgerMerge(s, c); itemLedgerMerge(s, c);
    }
  } catch (e) { err = String(e); }
  out.R11 = { err, revive: s.items.revive, shield: s.items.shield, booster: s.boosterRuns, coins: s.coins,
    protoClean: Object.getPrototypeOf(s.itemLedger.revive.earned) === Object.prototype }; }
// 경계값: 알 수 없는 아이템·0개 지급·빈 상태 사용
{ const s = init({}); out.itemEdge = [itemAdd(s, 'dA', 'gold', 1), itemAdd(s, 'dA', 'revive', 0), itemUse(s, 'dA', 'revive'),
  itemAdd(s, 'dA', 'revive', 1), itemUse(s, 'dA', 'revive'), itemUse(s, 'dA', 'revive'),
  itemUse(s, 'dA', 'nope'), JSON.stringify(s.itemLedger.revive)]; }

// ───── #154 QA 2차: 구 버전 앱(원장 모름)과 신 버전 혼용 O1~O8 ─────
// Firestore set(merge:true) 흉내: 중첩 맵은 필드별로 합치고, 배열·값은 덮어쓴다.
const fsMerge = (dst, src) => {
  for (const k in src) {
    const v = src[k];
    if (v && typeof v === 'object' && !Array.isArray(v) && dst[k] && typeof dst[k] === 'object' && !Array.isArray(dst[k])) fsMerge(dst[k], v);
    else dst[k] = clone(v);
  }
  return dst;
};
// 구 버전 앱: 시작 때 coins를 max 병합, 이후 coins만 직접 증감, 자기 SAVE를 merge 저장.
const oldPull = (o, cloud) => { o.coins = Math.max(+o.coins || 0, +cloud.coins || 0); return o; };
const oldPush = (cloud, o) => fsMerge(cloud, clone(o));
const newPush = (cloud, s) => fsMerge(cloud, clone(s));
const newPull = (s, cloud) => { ledgerMerge(s, clone(cloud)); return s.coins; };
// O1 신(A) 1000 → 구(B) +200 → A 병합 1200, 재실행 1200, 이후 A 구매 500 → 700(재병합에도 700)
{ const cloud = {}; const a = init({}); ledgerAdd(a, 'dA', 1000); newPush(cloud, a);
  const b = oldPull({ coins: 0 }, cloud); b.coins += 200; oldPush(cloud, b);
  const merged = newPull(a, cloud); const reload = init(clone(a)).coins;
  ledgerSpend(a, 'dA', 500); newPush(cloud, a); const again = newPull(a, cloud);
  out.O1 = { cloudCoins: 1200, merged, reload, again, cloudAfter: cloud.coins }; }
// O2 구(B)에서 300 구매 → 신(A)에 반영(공짜 구매 아님)
{ const cloud = {}; const a = init({}); ledgerAdd(a, 'dA', 1000); newPush(cloud, a);
  const b = oldPull({ coins: 0 }, cloud); b.coins -= 300; oldPush(cloud, b);
  out.O2 = newPull(a, cloud); }
// O3 같은 구 버전 스냅샷을 신 기기 둘(A·C)이 각각 병합 후 서로 병합 → 한 번만 반영
{ const cloud = {}; const a = init({}); ledgerAdd(a, 'dA', 1000); newPush(cloud, a);
  const c = init({}); newPull(c, cloud);
  const b = oldPull({ coins: 0 }, cloud); b.coins += 150; oldPush(cloud, b);
  newPull(a, cloud); newPull(c, cloud); newPull(a, clone(c)); newPull(c, clone(a)); newPull(a, cloud);
  out.O3 = [a.coins, c.coins]; }
// O4 구(B)가 +100 저장(A가 봄) 뒤 +50 더 저장(C가 봄) → 교차 병합 1150(1250 아님)
{ const cloud = {}; const a = init({}); ledgerAdd(a, 'dA', 1000); newPush(cloud, a);
  const c = init({}); newPull(c, cloud);
  const b = oldPull({ coins: 0 }, cloud); b.coins += 100; oldPush(cloud, b);
  newPull(a, cloud);
  b.coins += 50; oldPush(cloud, b); newPull(c, cloud);
  newPull(a, clone(c)); newPull(c, clone(a));
  out.O4 = [a.coins, c.coins]; }
// O5 같은 기기에서 구 버전으로 되돌려 씀(로컬 SAVE에 원장·도장 남은 채 coins만 +40) → 업데이트 후 반영, 재로드 불변
{ const s = init({}); ledgerAdd(s, 'dA', 500); const raw = clone(s);
  raw.coins += 40;                       // 구 버전 앱의 판 정산
  const up = init(raw); const again = init(clone(up));
  out.O5 = { up: up.coins, again: again.coins }; }
// O6 신·구 번갈아 여러 번: A+100, B+10, A+5, B(재시작)+10 → 125
{ const cloud = {}; const a = init({}); ledgerAdd(a, 'dA', 100); newPush(cloud, a);
  let b = oldPull({ coins: 0 }, cloud); b.coins += 10; oldPush(cloud, b);
  newPull(a, cloud); ledgerAdd(a, 'dA', 5); newPush(cloud, a);
  b = oldPull(b, cloud); b.coins += 10; oldPush(cloud, b);
  newPull(a, cloud); newPush(cloud, a); const reload = init(clone(a)).coins;
  out.O6 = { a: a.coins, reload, cloud: cloud.coins }; }
// O7 신 버전끼리 동시 저장(클라우드 원장은 키 합집합, coins·도장은 마지막 저장 기기 값) → 오탐 없음
{ const cloud = {}; const base = init({}); ledgerAdd(base, 'dA', 1000); newPush(cloud, base);
  const a = clone(base), c = init({}); newPull(c, cloud);
  ledgerSpend(a, 'dA', 300); ledgerAdd(c, 'dC', 70);
  newPush(cloud, a); newPush(cloud, c);   // 서로 병합하지 않은 채 저장
  newPull(a, cloud); newPull(c, cloud);
  const oKeys = Object.keys(a.coinLedger.earned).concat(Object.keys(a.coinLedger.spent)).filter(k => k[0] === 'o');
  out.O7 = { a: a.coins, c: c.coins, oKeys: oKeys.length }; }
// O8 도장이 비정상이거나 coins가 숫자가 아니면 무시(예외 없음)
{ const s = init({}); ledgerAdd(s, 'dA', 100); let err = null;
  try {
    for (const c of [{ coinLedger: s.coinLedger, coinCheck: 'x', coins: 999 },
                     { coinLedger: s.coinLedger, coinCheck: { c: -1, e: 1, s: 0 }, coins: 999 },
                     { coinLedger: s.coinLedger, coinCheck: { c: 100, e: 100, s: 0 }, coins: 'abc' },
                     { coinLedger: s.coinLedger, coinCheck: [100, 100, 0], coins: 999 }]) ledgerMerge(s, clone(c));
  } catch (e) { err = String(e); }
  out.O8 = { err, coins: s.coins, stampOk: s.coinCheck.c === s.coins }; }

console.log(JSON.stringify(out));
''';

void main() {
  final html = File('assets/www/index.html').readAsStringSync();
  const begin = '// #154-LEDGER-BEGIN';
  const end = '// #154-LEDGER-END';

  group('코인 원장 배선', () {
    test('원장 블록이 있고 잔액을 직접 더하거나 빼는 코드가 없다', () {
      expect(html, contains(begin));
      expect(html, contains(end));
      expect(RegExp(r'SAVE\.coins\s*[-+]=').hasMatch(html), isFalse,
          reason: 'addCoins/spendCoins만 써야 한다');
      expect(RegExp(r'SAVE\.coins\s*=[^=]').hasMatch(html), isFalse,
          reason: '잔액은 ledgerRecalc만 계산한다');
    });

    test('mergeCloud는 잔액 max 병합 대신 원장 병합을 쓴다', () {
      final i = html.indexOf('function mergeCloud(');
      final body = html.substring(i, html.indexOf('\n}', i));
      expect(body, contains('ledgerMerge(SAVE, c)'));
      expect(body, isNot(contains('_maxNum(SAVE.coins')));
    });

    test('load()가 원장을 보장하고, 구매 3경로가 spendCoins를 쓴다', () {
      final i = html.indexOf('function load()');
      final body = html.substring(i, html.indexOf('\n}', i));
      expect(body, contains('ledgerInit(s)'));
      expect('spendCoins(sk.price)'.allMatches(html).length, 1);
      expect('spendCoins(it.price)'.allMatches(html).length, 2);
    });

    test('#155 소모품: 직접 증감 없음, 4개 사용·지급 지점이 원장 함수를 거친다', () {
      // PRD §3.3 grep: 코인·소모품 직접 증감/대입이 하나도 없어야 한다(파생값은 ledgerRecalc/itemRecalc만 계산)
      final direct = RegExp(
          r'SAVE\.(coins|boosterRuns|items(\.\w+|\[[^\]]*\])?)\s*([-+]=|--|\+\+|=[^=])');
      final hits = html
          .split('\n')
          .where((l) => direct.hasMatch(l) && !l.trimLeft().startsWith('//'))
          .toList();
      expect(hits, isEmpty, reason: hits.join('\n'));
      expect(html, contains("runBooster = useItem('booster');"));
      expect(html, contains("if (!useItem('revive')) return;"));
      expect(html, contains("shieldReady && useItem('shield')"));
      expect(html, contains("addItem(it.id, it.id === 'booster' ? BOOSTER_PACK_RUNS : 1);"));
      expect(html, contains("addItem(rw.item, rw.item === 'booster' ? BOOSTER_PACK_RUNS : 1);"));
      final i = html.indexOf('function mergeCloud(');
      final body = html.substring(i, html.indexOf('\n}', i));
      expect(body, contains('itemLedgerMerge(SAVE, c);'));
      expect(body, isNot(contains('_maxNum(SAVE.items')));
      final j = html.indexOf('function load()');
      expect(html.substring(j, html.indexOf('\n}', j)), contains('itemLedgerInit(s)'));
      expect(html, isNot(contains('cloudPushNow')));
    });

    test('기기 ID는 SAVE가 아니라 별도 로컬 키에 둔다', () {
      expect(html, contains("const DEVICE_ID_KEY = 'bt_device_id'"));
      expect(html, isNot(contains('SAVE.deviceId')));
    });
  });

  group('코인 원장 동작 (node)', () {
    final hasNode = () {
      try {
        return Process.runSync('node', ['--version']).exitCode == 0;
      } catch (_) {
        return false;
      }
    }();

    late Map<String, dynamic> r;
    setUpAll(() {
      if (!hasNode) return;
      final b = html.indexOf(begin), e = html.indexOf(end);
      final code = html.substring(b, e) + _scenarios;
      final dir = Directory.systemTemp.createTempSync('bt_ledger_');
      final f = File('${dir.path}/ledger.js')..writeAsStringSync(code);
      final p = Process.runSync('node', [f.path]);
      dir.deleteSync(recursive: true);
      expect(p.exitCode, 0, reason: '${p.stderr}');
      r = jsonDecode((p.stdout as String).trim()) as Map<String, dynamic>;
    });

    test('구 버전 잔액 이관·새 설치', () {
      expect(r['migrate'], {'coins': 840, 'legacy': 840, 'spent': 0});
      expect(r['freshCoins'], 0);
    }, skip: hasNode ? false : 'node 없음');

    test('오프라인·첫 동기화 전 구매 후 병합해도 코인이 되살아나지 않음', () {
      expect(r['offline'], {'ok': true, 'coins': 0});
    }, skip: hasNode ? false : 'node 없음');

    test('두 기기 동시 구매 — 두 차감 모두 반영(2000-1500-1200 → 0, 음수 표시 없음)', () {
      expect(r['concurrent']['a'], 0);
      expect(r['concurrent']['b'], 0);
    }, skip: hasNode ? false : 'node 없음');

    test('두 기기 획득 합산·멱등 병합', () {
      expect(r['earnBoth'], 150);
      expect(r['idempotent'], 180);
    }, skip: hasNode ? false : 'node 없음');

    test('원장 없는 구 버전 클라우드 호환·이중 이관 방지', () {
      expect(r['legacyCloud'], 200);
      expect(r['legacyRestore'], 700);
      expect(r['dualMigrate'], 500);
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R1·R2 구매 직후 종료·첫 동기화 전 구매 → 코인 100', () {
      expect(r['R1'], 100);
      expect(r['R2'], 100);
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R3 소모품 사용 후 종료 → 되살아나지 않음', () {
      expect(r['R3'], {
        'u': [true, true, true],
        'revive': 1,
        'shield': 0,
        'booster': 2,
      });
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R4·R5 두 기기 획득·번갈아 사용', () {
      expect(r['R4'], [1150, 1150]);
      expect(r['R5'], [1200, 1200]);
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R6 두 기기 중복 사용 → 표시 0·구매 불가·빚 먼저 상환', () {
      expect(r['R6'], {
        'raw': -1000,
        'shown': 0,
        'canBuy': false,
        'rawAfter': -700,
        'shownAfter': 0,
        'canBuyAfter': false,
        'itemShown': 0,
        'itemUse': false,
      });
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R7·R8 구버전 이관(로컬만·둘 다), 두 번 이관 없음', () {
      expect(r['R7'], {
        'coins': 800,
        'revive': 2,
        'shield': 0,
        'booster': 4,
        'legacyItem': 0,
        'base': 4,
      });
      expect(r['R7again'], 4);
      expect(r['R8'], {'coins': 900, 'revive': 3, 'booster': 2, 'afterBuy': 400});
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R9 재설치 복원(새 기기 ID는 0부터)', () {
      expect(r['R9'], {'coins': 510, 'booster': 2, 'dN': 10, 'dA': 700});
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R10 멱등·순서 무관(같은 코인 두 번 지급 없음)', () {
      expect(r['R10']['ab'], r['R10']['ab2']);
      expect(r['R10']['ab'], r['R10']['ba']);
      expect(r['R10']['ab'], '[250,0,2,0]');
    }, skip: hasNode ? false : 'node 없음');

    test('#155 R11 잘못된 클라우드 값 → 예외 없음·무시', () {
      expect(r['R11'], {
        'err': null,
        'revive': 1,
        'shield': 0,
        'booster': 0,
        'coins': 10,
        'protoClean': true,
      });
      expect(r['itemEdge'],
          [false, false, false, true, true, false, false, '{"earned":{"dA":1},"spent":{"dA":1}}']);
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O1 구 버전에서 번 코인이 신 버전 병합·재실행 후에도 남음', () {
      expect(r['O1'], {
        'cloudCoins': 1200,
        'merged': 1200,
        'reload': 1200,
        'again': 700,
        'cloudAfter': 700,
      });
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O2 구 버전 구매도 반영(공짜 구매 아님)', () {
      expect(r['O2'], 700);
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O3·O4 같은 구 버전 변동은 여러 기기·여러 번 병합해도 한 번만', () {
      expect(r['O3'], [1150, 1150]);
      expect(r['O4'], [1150, 1150]);
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O5 같은 기기 구 버전 되돌림 후 업데이트·재로드', () {
      expect(r['O5'], {'up': 540, 'again': 540});
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O6 신·구 번갈아 획득 → 모두 합산', () {
      expect(r['O6'], {'a': 125, 'reload': 125, 'cloud': 125});
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O7 신 버전끼리 동시 저장은 구 버전 변동으로 오탐하지 않음', () {
      expect(r['O7'], {'a': 770, 'c': 770, 'oKeys': 0});
    }, skip: hasNode ? false : 'node 없음');

    test('#154 QA2 O8 비정상 도장·coins 무시', () {
      expect(r['O8'], {'err': null, 'coins': 100, 'stampOk': true});
    }, skip: hasNode ? false : 'node 없음');

    test('잔액 부족 시 불변·비정상 값 무시·지급 경계값', () {
      expect(r['insufficient'], {'ok': false, 'same': true});
      expect(r['sanitize'], 70);
      expect(r['sanitizeCloud'], 10);
      expect(r['addEdge'], 2);
    }, skip: hasNode ? false : 'node 없음');
  });
}
