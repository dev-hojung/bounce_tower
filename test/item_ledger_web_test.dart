// #156 — 소모품(부활권·보호막·부스터) 기기별 원장 병합 시나리오 S1~S12, 배선, 기기 ID.
// 원장 구현은 #155(itemLedger = {revive|shield|booster: {earned:{기기ID:n}, spent:{기기ID:n}}}).
// #156 PRD의 got/used는 earned/spent와 같은 의미다(코인 원장과 이름을 맞춤).
// index.html의 `// #154-LEDGER-BEGIN` ~ `// #154-LEDGER-END`(순수 함수)와 기기 ID 블록을 잘라
// node로 실행한다. node가 없으면 동작 검사만 건너뛰고 배선(문자열) 검사는 항상 돈다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _scenarios = r'''
const out = {};
const clone = o => JSON.parse(JSON.stringify(o));
const init = s => { ledgerInit(s); itemLedgerInit(s); return s; };
const cnt = s => ({ revive: s.items.revive, shield: s.items.shield, booster: s.boosterRuns });

// S1 구 버전 이관
{ const s = init({ items: { revive: 2, shield: 1, booster: 1 }, boosterRuns: 2 });
  out.S1 = Object.assign(cnt(s), { itemsBooster: s.items.booster,
    legacy: ['revive', 'shield', 'booster'].map(k => s.itemLedger[k].earned.legacy || 0),
    usedEmpty: ['revive', 'shield', 'booster'].every(k => Object.keys(s.itemLedger[k].spent).length === 0) }); }

// S2 새로 설치
{ out.S2 = cnt(init({})); }

// S3 오프라인 사용 후 병합 (세 항목)
{ const r = {};
  for (const k of ['revive', 'shield', 'booster']) {
    const s = init({}); itemAdd(s, 'dA', k, 1);
    const cloud = clone(s);                 // 사용 전 마지막 백업
    const ok = itemUse(s, 'dA', k);         // 오프라인 사용(클라우드 미반영)
    const re = init(clone(s));              // 재실행(load)
    itemLedgerMerge(re, cloud);
    r[k] = { ok, after: cnt(re)[k] };
  }
  out.S3 = r; }

// S4 두 기기 동시 사용 → 0, 이후 획득으로 부족분 상환
{ const base = init({}); itemAdd(base, 'dA', 'revive', 1);
  const a = clone(base), b = clone(base);
  const ua = itemUse(a, 'dA', 'revive'), ub = itemUse(b, 'dB', 'revive');
  const snapA = clone(a);
  itemLedgerMerge(a, clone(b)); itemLedgerMerge(b, snapA);
  const r = { ua, ub, a: a.items.revive, b: b.items.revive, canUse: itemUse(a, 'dA', 'revive') };
  itemAdd(a, 'dA', 'revive', 1); r.afterOne = a.items.revive; r.useAfterOne = itemUse(clone(a), 'dA', 'revive');
  itemAdd(a, 'dA', 'revive', 1); r.afterTwo = a.items.revive;
  out.S4 = r; }

// S5 두 기기 각각 획득(상점·출석)
{ const base = init({}); const a = clone(base), b = clone(base);
  itemAdd(a, 'dA', 'shield', 1); itemAdd(b, 'dB', 'shield', 1);
  itemLedgerMerge(a, clone(b)); out.S5 = a.items.shield; }

// S6 지급과 사용이 섞임 (부스터)
{ const base = init({}); const a = clone(base), b = clone(base);
  itemAdd(a, 'dA', 'booster', 3); itemUse(a, 'dA', 'booster');
  itemAdd(b, 'dB', 'booster', 3); itemUse(b, 'dB', 'booster');
  const snapA = clone(a);
  itemLedgerMerge(a, clone(b)); itemLedgerMerge(b, snapA);
  out.S6 = [a.boosterRuns, b.boosterRuns]; }

// S7 원장 없는 구 클라우드
{ const s = init({ items: { revive: 2 } }); itemUse(s, 'dA', 'revive');
  itemLedgerMerge(s, { items: { revive: 2 } });
  const n = init({}); itemLedgerMerge(n, { items: { revive: 2 } });
  out.S7 = { used: s.items.revive, fresh: n.items.revive }; }

// S8 두 기기가 각각 이관 → 두 배 아님
{ const a = init({ items: { revive: 2 } }), b = init({ items: { revive: 2 } });
  itemLedgerMerge(a, clone(b)); out.S8 = a.items.revive; }

// S9 개수 부족 → false, 데이터 불변
{ const s = init({}); const before = JSON.stringify(s);
  out.S9 = { ok: itemUse(s, 'dA', 'shield'), same: before === JSON.stringify(s) }; }

// S10 같은 클라우드 두 번 병합(멱등), 순서 무관
{ const s = init({ items: { revive: 3 } }); itemAdd(s, 'dA', 'booster', 3); itemUse(s, 'dA', 'revive');
  const c = clone(s); c.itemLedger.shield.earned.dB = 2;
  const x = clone(s); itemLedgerMerge(x, c); const once = JSON.stringify(x.itemLedger);
  itemLedgerMerge(x, c); const twice = JSON.stringify(x.itemLedger);
  const y = clone(c); itemLedgerMerge(y, clone(s));
  out.S10 = { same: once === twice, x: cnt(x), y: cnt(y) }; }

// S11 비정상 값
{ const r = {};
  const s = init({ items: { revive: 9 }, itemLedger: {
    revive: { earned: { dA: 3, dX: -1, dY: 'abc', dZ: NaN, dI: Infinity }, spent: { dA: '1' } },
    shield: null, booster: 'x', evil: { earned: { dA: 99 } } } });
  r.clean = cnt(s); r.evilKept = 'evil' in s.itemLedger;
  const n = init({ items: { revive: 2 }, itemLedger: null }); r.nullMigrate = n.items.revive;
  const t = init({}); itemLedgerMerge(t, { itemLedger: { revive: { earned: { dA: -5, z: Infinity }, spent: null } } });
  r.cloudClean = t.items.revive;
  const arr = init({ items: { revive: 1 }, itemLedger: [] }); r.arrayMigrate = arr.items.revive;
  for (const bad of [null, 5, 'str', [], { itemLedger: 7 }]) { const u = init({}); itemLedgerMerge(u, bad); }
  const a = init({}); r.add0 = itemAdd(a, 'dA', 'revive', 0); r.addNeg = itemAdd(a, 'dA', 'revive', -5);
  r.addUnknown = itemAdd(a, 'dA', 'evil', 1); r.useUnknown = itemUse(a, 'dA', 'evil');
  itemAdd(a, 'dA', 'revive', 2.9); r.addFrac = a.items.revive;
  out.S11 = r; }

// S12 코인과 독립
{ const s = init({ coins: 500 }); const before = JSON.stringify([s.coins, s.coinLedger]);
  itemAdd(s, 'dA', 'revive', 1); itemUse(s, 'dA', 'revive'); itemLedgerMerge(s, { items: { shield: 3 }, coins: 9999 });
  out.S12 = before === JSON.stringify([s.coins, s.coinLedger]); }

// ───── #157 회귀 보강 N1~N8·E1·E2 (#157 PRD §F3) ─────
const trio = s => [s.items.revive, s.items.shield, s.boosterRuns];
const rawOf = (s, k) => itemRaw(s, k);
// N1 구 버전 이관(보호막 0이 아님) → 두 번 다시 로드해도 두 번 이관 없음
{ const s = init({ items: { revive: 1, shield: 2, booster: 0 }, boosterRuns: 0 });
  const s2 = init(clone(s)), s3 = init(clone(s2));
  out.N1 = { first: trio(s), third: trio(s3), legacy: s3.itemLedger.shield.earned.legacy,
    sameLedger: JSON.stringify(s.itemLedger) === JSON.stringify(s3.itemLedger) }; }
// N2 원장 있는 로컬(보호막 1개 사용) + 원장 없는 구 클라우드 → 3종 모두 legacy max(두 배 아님)
{ const s = init({ items: { shield: 2 } }); itemUse(s, 'dA', 'shield');
  const old = { items: { revive: 1, shield: 2 }, boosterRuns: 3 };
  itemLedgerMerge(s, clone(old)); const once = trio(s);
  itemLedgerMerge(s, clone(old)); out.N2 = { once, twice: trio(s) }; }
// N4 오프라인에서 획득·사용 섞임(출석 보호막 +1, 상점 부스터 +3, 부스터 1판 사용) → 재실행 → 옛 클라우드 병합
{ const base = init({}); const cloud = clone(base); const a = clone(base);
  itemAdd(a, 'dA', 'shield', 1); itemAdd(a, 'dA', 'booster', 3); const used = itemUse(a, 'dA', 'booster');
  const re = init(clone(a)); itemLedgerMerge(re, cloud);
  out.N4 = { used, shield: re.items.shield, booster: re.boosterRuns }; }
// N6 부스터 동시 사용: 공통 3판에서 A 2판·B 2판 → 병합 후 0(원래 값 −1), 사용 불가, 상점 +3판 → 2
{ const base = init({}); itemAdd(base, 'dS', 'booster', 3);
  const a = clone(base), b = clone(base);
  const ua = [itemUse(a, 'dA', 'booster'), itemUse(a, 'dA', 'booster')];
  const ub = [itemUse(b, 'dB', 'booster'), itemUse(b, 'dB', 'booster')];
  const snapA = clone(a); itemLedgerMerge(a, clone(b)); itemLedgerMerge(b, snapA);
  const r = { ua, ub, a: a.boosterRuns, b: b.boosterRuns, raw: rawOf(a, 'booster'), canUse: itemUse(a, 'dA', 'booster') };
  itemAdd(a, 'dA', 'booster', 3); r.afterShop = a.boosterRuns;
  out.N6 = r; }
// N7 3종 모두 0이 아닌 상태 멱등·순서 무관: merge(a,b) = merge(merge(a,b),b) = merge(b,a)
{ const a = init({ items: { revive: 2, shield: 1 } }); itemAdd(a, 'dA', 'booster', 3);
  itemUse(a, 'dA', 'revive'); itemUse(a, 'dA', 'shield'); itemUse(a, 'dA', 'booster');
  const b = init({}); itemAdd(b, 'dB', 'revive', 1); itemAdd(b, 'dB', 'shield', 1); itemAdd(b, 'dB', 'booster', 3);
  const ab = clone(a); itemLedgerMerge(ab, clone(b));
  const abb = clone(ab); itemLedgerMerge(abb, clone(b)); itemLedgerMerge(abb, clone(ab));
  const ba = clone(b); itemLedgerMerge(ba, clone(a));
  out.N7 = { ab: trio(ab), abb: trio(abb), ba: trio(ba),
    sameLedger: JSON.stringify(ab.itemLedger) === JSON.stringify(abb.itemLedger) }; }
// N8 같은 구 클라우드(원장 없음)를 3번 연속 병합 → 매번 같음
{ const s = init({}); const old = { items: { revive: 2, shield: 1 }, boosterRuns: 2 }; const r = [];
  for (let i = 0; i < 3; i++) { itemLedgerMerge(s, clone(old)); r.push(trio(s)); }
  out.N8 = r; }
// E1 악용 재현: 동기화된 3개 → [오프라인 사용 → 재실행 → 옛 클라우드 병합]을 반복해도 매번 1씩 줄고 0에서 멈춤
{ const r = {};
  for (const k of ['revive', 'shield', 'booster']) {
    let s = init({}); itemAdd(s, 'dA', k, 3); const stale = clone(s); const seq = [];
    for (let i = 0; i < 4; i++) {
      const ok = itemUse(s, 'dA', k);
      s = init(clone(s)); itemLedgerMerge(s, clone(stale));
      seq.push([ok, k === 'booster' ? s.boosterRuns : s.items[k]]);
    }
    r[k] = seq;
  }
  out.E1 = r; }
// E2 두 기기 주고받기 병합 5회 반복 → 값·원장 고정(누적·복구 없음)
{ const base = init({ items: { revive: 2, shield: 2 }, boosterRuns: 3 });
  const a = clone(base), b = clone(base);
  itemUse(a, 'dA', 'revive'); itemUse(a, 'dA', 'booster'); itemAdd(a, 'dA', 'shield', 1);
  itemUse(b, 'dB', 'shield'); itemUse(b, 'dB', 'booster'); itemAdd(b, 'dB', 'revive', 1);
  const seen = new Set();
  for (let i = 0; i < 5; i++) { itemLedgerMerge(a, clone(b)); itemLedgerMerge(b, clone(a));
    seen.add(JSON.stringify([trio(a), trio(b), a.itemLedger, b.itemLedger])); }
  out.E2 = { a: trio(a), b: trio(b), stable: seen.size === 1 }; }

// 기기 ID: crypto 사용·형식·영구 보관·폴백
{ const store = {};
  globalThis.localStorage = { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); } };
  const id1 = deviceId(); _deviceId = null; const id2 = deviceId();
  const ids = new Set(); for (let i = 0; i < 2000; i++) ids.add(_deviceRand8());
  const realCrypto = globalThis.crypto; let fb;
  try { Object.defineProperty(globalThis, 'crypto', { value: undefined, configurable: true }); fb = _deviceRand8(); }
  finally { Object.defineProperty(globalThis, 'crypto', { value: realCrypto, configurable: true }); }
  out.dev = { id1, persisted: store.bt_device_id === id1, stable: id1 === id2,
    fmt: /^d[a-z0-9]{6,24}$/.test(id1), uniq: ids.size, fallback: fb }; }

console.log(JSON.stringify(out));
''';

void main() {
  final html = File('assets/www/index.html').readAsStringSync();
  const begin = '// #154-LEDGER-BEGIN';
  const end = '// #154-LEDGER-END';
  String fnBody(String sig) {
    final i = html.indexOf(sig);
    expect(i, greaterThanOrEqualTo(0), reason: sig);
    return html.substring(i, html.indexOf('\n}', i));
  }

  group('소모품 원장 배선 (#156)', () {
    test('코인·소모품을 직접 증감·대입하는 코드가 없다 (#155 QA 보강 정규식)', () {
      // QA 제시식: SAVE.coins / SAVE.boosterRuns / SAVE.items.<필드> / SAVE.items[...] 전부 찾은 뒤
      // 증감·대입만 남긴다. 파생값 계산(ledgerRecalc/itemRecalc)은 s.*를 쓰므로 걸리지 않는다.
      final ref = RegExp(
          r'SAVE\.(coins|boosterRuns)|SAVE\.items(\.[A-Za-z_$][A-Za-z0-9_$]*|\[[^\]]+\])');
      final write = RegExp(
          r'SAVE\.(coins|boosterRuns|items(\.[A-Za-z_$][A-Za-z0-9_$]*|\[[^\]]+\])?)\s*([-+*/]=|--|\+\+|=(?!=))');
      final lines = html.split('\n');
      final refs = lines.where((l) => ref.hasMatch(l) && !l.trimLeft().startsWith('//'));
      expect(refs, isNotEmpty, reason: '읽기 지점은 있어야 한다(검사식 자체 확인)');
      final hits = refs.where(write.hasMatch).toList();
      expect(hits, isEmpty, reason: hits.join('\n'));
      expect(RegExp(r'(\+\+|--)\s*SAVE\.(boosterRuns|items)').hasMatch(html), isFalse);
    });

    test('사용 3곳은 useItem, 지급 2곳(상점·출석)은 addItem', () {
      expect(fnBody('function startGame('), contains("runBooster = useItem('booster');"));
      expect(fnBody('function reviveWithItem('), contains("if (!useItem('revive')) return;"));
      expect(html, contains("shieldReady && useItem('shield')"));
      expect(fnBody('function onBuyItem('),
          contains("addItem(it.id, it.id === 'booster' ? BOOSTER_PACK_RUNS : 1);"));
      expect(fnBody('function applyReward('),
          contains("addItem(rw.item, rw.item === 'booster' ? BOOSTER_PACK_RUNS : 1);"));
      expect(html, contains('const BOOSTER_PACK_RUNS = 3;'));
      expect(html, contains('const LEGACY_BOOSTER_ITEM_RUNS = 3;'));
    });

    test('mergeCloud는 itemLedgerMerge, load()는 itemLedgerInit', () {
      final m = fnBody('function mergeCloud(');
      expect(m, contains('itemLedgerMerge(SAVE, c);'));
      expect(m, isNot(contains('_maxNum(SAVE.items')));
      expect(m, isNot(contains('boosterRuns =')));
      final l = fnBody('function load()');
      expect(l.indexOf('ledgerInit(s)'), lessThan(l.indexOf('itemLedgerInit(s)')));
    });

    test('기기 ID는 crypto.getRandomValues 우선, SAVE에 복사하지 않는다', () {
      expect(fnBody('function _deviceRand8('), contains('crypto.getRandomValues'));
      expect(fnBody('function deviceId('), contains('_deviceRand8()'));
      expect(html, isNot(contains('SAVE.deviceId')));
      expect(fnBody('function load()'), isNot(contains('deviceId')));
    });
  });

  group('소모품 원장 동작 (node, #156 S1~S12)', () {
    final hasNode = () {
      try {
        return Process.runSync('node', ['--version']).exitCode == 0;
      } catch (_) {
        return false;
      }
    }();
    final skip = hasNode ? false : 'node 없음';

    late Map<String, dynamic> r;
    setUpAll(() {
      if (!hasNode) return;
      final b = html.indexOf(begin), e = html.indexOf(end);
      final d = html.indexOf("const DEVICE_ID_KEY = 'bt_device_id'");
      final de = html.indexOf('function addCoins(', d);
      expect([b, e, d, de].every((x) => x >= 0), isTrue);
      // let _deviceId를 var로 바꿔 시나리오에서 캐시를 초기화할 수 있게 한다(동작은 같음).
      final dev = html.substring(d, de).replaceFirst('let _deviceId', 'var _deviceId');
      final code = html.substring(b, e) + dev + _scenarios;
      final dir = Directory.systemTemp.createTempSync('bt_item_ledger_');
      final f = File('${dir.path}/item_ledger.js')..writeAsStringSync(code);
      final p = Process.runSync('node', [f.path]);
      dir.deleteSync(recursive: true);
      expect(p.exitCode, 0, reason: '${p.stderr}');
      r = jsonDecode((p.stdout as String).trim()) as Map<String, dynamic>;
    });

    test('S1 구 버전 이관: 부활 2·보호막 1·부스터 2판+items.booster 1개(3판)=5판', () {
      expect(r['S1'], {
        'revive': 2, 'shield': 1, 'booster': 5, 'itemsBooster': 0,
        'legacy': [2, 1, 5], 'usedEmpty': true,
      });
    }, skip: skip);

    test('S2 새로 설치 → 모두 0', () {
      expect(r['S2'], {'revive': 0, 'shield': 0, 'booster': 0});
    }, skip: skip);

    test('S3 오프라인 사용 후 병합 → 되살아나지 않음(부활·보호막·부스터)', () {
      for (final k in ['revive', 'shield', 'booster']) {
        expect(r['S3'][k], {'ok': true, 'after': 0}, reason: k);
      }
    }, skip: skip);

    test('S4 두 기기 동시 사용 → 둘 다 0, 음수 없음, 다음 획득이 부족분 상환', () {
      expect(r['S4'], {
        'ua': true, 'ub': true, 'a': 0, 'b': 0, 'canUse': false,
        'afterOne': 0, 'useAfterOne': false, 'afterTwo': 1,
      });
    }, skip: skip);

    test('S5 두 기기 각각 획득 → 합산 2', () => expect(r['S5'], 2), skip: skip);

    test('S6 지급·사용 혼합(부스터 +3−1, +3−1) → 4판', () {
      expect(r['S6'], [4, 4]);
    }, skip: skip);

    test('S7 원장 없는 구 클라우드: 사용분 유지 1, 새 기기 복원 2', () {
      expect(r['S7'], {'used': 1, 'fresh': 2});
    }, skip: skip);

    test('S8 두 기기 각각 이관 → 2 (두 배 아님)', () => expect(r['S8'], 2), skip: skip);

    test('S9 개수 부족 → false, 데이터 불변', () {
      expect(r['S9'], {'ok': false, 'same': true});
    }, skip: skip);

    test('S10 멱등·순서 무관', () {
      expect(r['S10']['same'], isTrue);
      expect(r['S10']['x'], r['S10']['y']);
      expect(r['S10']['x'], {'revive': 2, 'shield': 2, 'booster': 3});
    }, skip: skip);

    test('S11 비정상 값은 버리거나 이관, 예외 없음', () {
      final s = r['S11'];
      // 원장이 있으면 items(9)는 무시, dA 3 − '1' 1 = 2. 잘못된 항목·모르는 키는 버림
      expect(s['clean'], {'revive': 2, 'shield': 0, 'booster': 0});
      expect(s['evilKept'], isFalse);
      expect(s['nullMigrate'], 2);
      expect(s['arrayMigrate'], 1);
      expect(s['cloudClean'], 0);
      expect([s['add0'], s['addNeg'], s['addUnknown'], s['useUnknown']], [false, false, false, false]);
      expect(s['addFrac'], 2);
    }, skip: skip);

    test('S12 소모품 함수는 coins·coinLedger를 바꾸지 않음', () {
      expect(r['S12'], isTrue);
    }, skip: skip);

    // ───── #157 회귀 보강 (대표 지정 4종: ①이관 ②오프라인 사용 후 동기화 ③두 기기 동시 사용 ④반복 병합) ─────
    test('#157 N1 ① 보호막 2개 이관, 세 번 로드해도 그대로', () {
      expect(r['N1'], {
        'first': [1, 2, 0], 'third': [1, 2, 0], 'legacy': 2, 'sameLedger': true,
      });
    }, skip: skip);

    test('#157 N2 ① 원장 있는 로컬 + 원장 없는 구 클라우드 → 3종 legacy max(두 배 아님), 재병합 불변', () {
      expect(r['N2'], {
        'once': [1, 1, 3], 'twice': [1, 1, 3],
      });
    }, skip: skip);

    test('#157 N4 ② 오프라인 획득·사용 혼합 후 옛 클라우드 병합 → 보호막 1·부스터 2판', () {
      expect(r['N4'], {'used': true, 'shield': 1, 'booster': 2});
    }, skip: skip);

    test('#157 E1 ② 악용 재현: 사용→재실행→옛 클라우드 병합 반복해도 복구 없음, 0에서 멈춤', () {
      for (final k in ['revive', 'shield', 'booster']) {
        expect(r['E1'][k], [
          [true, 2], [true, 1], [true, 0], [false, 0],
        ], reason: k);
      }
    }, skip: skip);

    test('#157 N6 ③ 부스터 동시 사용(3판에서 2+2) → 0·사용 불가·부족분 1판 상환 후 2판', () {
      expect(r['N6'], {
        'ua': [true, true], 'ub': [true, true], 'a': 0, 'b': 0, 'raw': -1,
        'canUse': false, 'afterShop': 2,
      });
    }, skip: skip);

    test('#157 N7 ④ 3종 모두 0이 아닌 상태 멱등·순서 무관', () {
      final n = r['N7'];
      expect(n['ab'], [2, 1, 5]);
      expect(n['abb'], n['ab']);
      expect(n['ba'], n['ab']);
      expect(n['sameLedger'], isTrue);
    }, skip: skip);

    test('#157 N8 ④ 같은 구 클라우드 3번 병합 → 매번 같음', () {
      expect(r['N8'], [
        [2, 1, 2], [2, 1, 2], [2, 1, 2],
      ]);
    }, skip: skip);

    test('#157 E2 ③④ 두 기기 주고받기 병합 5회 → 값·원장 고정', () {
      expect(r['E2'], {
        'a': [2, 2, 1], 'b': [2, 2, 1], 'stable': true,
      });
    }, skip: skip);

    test('기기 ID: 형식·영구 보관·재사용, 충돌 없음, crypto 없으면 폴백', () {
      final d = r['dev'];
      expect(d['fmt'], isTrue, reason: d['id1']);
      expect(d['persisted'], isTrue);
      expect(d['stable'], isTrue);
      expect(d['uniq'], 2000);
      expect(RegExp(r'^[a-z0-9]{8}$').hasMatch(d['fallback'] as String), isTrue);
    }, skip: skip);
  });
}
