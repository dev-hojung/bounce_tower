// #164 — 기기 ID(bt_device_id) 회귀 테스트 D1~D9, 유출 검사 L1·L3·L4 (node 하네스).
// index.html의 `// #154-LEDGER-BEGIN` ~ `// #154-LEDGER-END`(장부 순수 함수)와
// 기기 ID 블록(`const DEVICE_ID_KEY` ~ `let SAVE = load();`, addCoins/addItem 포함)을 잘라 node로 실행한다.
// 실제 페이지 흐름(load·save·cloudSave payload·mergeCloud)은 tool/webtest/device_id_flow.mjs가 확인한다(L1·L2·L3).
// 돌연변이 확인용으로 BT_HTML 환경변수로 다른 index.html을 지정할 수 있다(기본: assets/www/index.html).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _scenarios = r'''
const out = {};
const clone = o => JSON.parse(JSON.stringify(o));
const realCrypto = globalThis.crypto;
const setCrypto = v => Object.defineProperty(globalThis, 'crypto', { value: v, configurable: true, writable: true });
// 저장소 목: setItem 호출 횟수를 센다. throwAll이면 모든 접근이 예외.
function mkStore(init, throwAll) {
  const store = Object.assign({}, init || {}); const st = { sets: 0, store };
  globalThis.localStorage = {
    getItem: k => { if (throwAll) throw new Error('blocked'); return k in store ? store[k] : null; },
    setItem: (k, v) => { if (throwAll) throw new Error('blocked'); st.sets++; store[k] = String(v); },
  };
  return st;
}
const fresh = () => { _deviceId = null; };
const FMT = /^d[a-z0-9]{6,24}$/;

// D1 구 형식 ID(#154: 'd' + 시각 base36 + Math.random 6자) → 그대로, 다시 저장 안 함
{ const old = 'd' + (1764000000000).toString(36) + 'k7f3a9';
  fresh(); const st = mkStore({ bt_device_id: old });
  const a = deviceId(), b = deviceId();
  out.D1 = { same: a === old && b === old, sets: st.sets, kept: st.store.bt_device_id === old }; }

// D2 지금 형식 ID → 그대로, 다시 저장 안 함
{ const cur = 'd' + (1764000000000).toString(36) + 'ab12cd34';
  fresh(); const st = mkStore({ bt_device_id: cur });
  out.D2 = { same: deviceId() === cur, sets: st.sets }; }

// D3 저장값 없음 → 새로 만들고 1회 저장
{ fresh(); const st = mkStore({}); const id = deviceId(); const again = deviceId();
  out.D3 = { id, fmt: FMT.test(id), tail8: /[a-z0-9]{8}$/.test(id), sets: st.sets,
    persisted: st.store.bt_device_id === id, stable: again === id }; }

// D4 비정상 저장값 → 새로 만들어 덮어씀
{ const r = {};
  for (const bad of ['', 'x', '_base', 'legacy', 'd!!', 'D1234567', 'd' + 'a'.repeat(25)]) {
    fresh(); const st = mkStore({ bt_device_id: bad }); const id = deviceId();
    r[JSON.stringify(bad)] = { replaced: id !== bad && FMT.test(id), sets: st.sets, saved: st.store.bt_device_id === id };
  }
  out.D4 = r; }

// D5 crypto 없음 → Math.random 폴백 8자
{ let v; try { setCrypto(undefined); v = _deviceRand8(); } finally { setCrypto(realCrypto); }
  out.D5 = v; }

// D6 getRandomValues가 예외 → 밖으로 안 나오고 8자
{ let v, threw = false;
  try { setCrypto({ getRandomValues() { throw new Error('QuotaExceeded'); } }); v = _deviceRand8(); }
  catch (e) { threw = true; } finally { setCrypto(realCrypto); }
  out.D6 = { v, threw }; }

// D7 crypto 정상 → getRandomValues 실제 호출(spy). 반환 무작위 값이 그대로 ID에 쓰이는지도 확인
{ let calls = 0; let v, idTail;
  try {
    setCrypto({ getRandomValues(a) { calls++; for (let i = 0; i < a.length; i++) a[i] = 35; return a; } });
    v = _deviceRand8();
    fresh(); mkStore({}); idTail = deviceId().slice(-8);
  } finally { setCrypto(realCrypto); }
  out.D7 = { calls, v, idTail }; }

// D8 localStorage 접근 자체가 예외 → 멈추지 않고 이번 세션 동안 같은 ID
{ fresh(); mkStore({}, true); let a, b, threw = false;
  try { a = deviceId(); b = deviceId(); } catch (e) { threw = true; }
  out.D8 = { threw, fmt: FMT.test(a || ''), stable: a === b }; }

// D9 무작위 8자 2,000개 중복 0
{ const ids = new Set(); for (let i = 0; i < 2000; i++) ids.add(_deviceRand8()); out.D9 = ids.size; }

// 유출 분석: 기기 ID 문자열이 원장 4종의 키 위치에만 나타나야 한다.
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
  for (const k of ['deviceId', 'dev', 'bt_device_id', 'device']) if (obj && k in obj) bad.push('top:' + k);
  return bad;
}

// L1(node) 코인·아이템 획득·사용 후 SAVE JSON — 키 위치 외 유출 0, 원장 키로는 실제로 쓰임
{ fresh(); mkStore({});
  SAVE = { nickname: 'Tester', items: { revive: 1 }, boosterRuns: 0, coins: 50 };
  ledgerInit(SAVE); itemLedgerInit(SAVE);
  addCoins(100); spendCoins(30); addItem('shield', 1); addItem('booster', 3); useItem('booster'); useItem('revive');
  const id = deviceId(); const json = JSON.parse(JSON.stringify(SAVE));
  out.L1 = { leaks: leaks(json, id), usedAsKey: json.coinLedger.earned[id] === 100 && json.coinLedger.spent[id] === 30
    && json.itemLedger.booster.earned[id] === 3 && json.itemLedger.booster.spent[id] === 1,
    coins: json.coins, items: [json.items.revive, json.items.shield, json.boosterRuns],
    // 검사기 자체 확인: 값으로 넣으면 잡아야 한다
    detectsValue: leaks(Object.assign(clone(json), { deviceId: id }), id).length > 0,
    detectsNested: leaks(Object.assign(clone(json), { stats: { who: id } }), id).length > 0,
    detectsWrongKey: leaks(Object.assign(clone(json), { missions: { [id]: 1 } }), id).length > 0 }; }

// L3 기기 A의 클라우드 payload를 빈 저장소(새 기기·재설치)에서 병합 → 새 ID, A 항목 불변
{ fresh(); mkStore({});
  SAVE = {}; ledgerInit(SAVE); itemLedgerInit(SAVE);
  addCoins(200); spendCoins(50); addItem('revive', 2); useItem('revive');
  const idA = deviceId(); const payload = clone(SAVE);
  fresh(); const stB = mkStore({});            // 새 기기: bt_device_id 없음
  SAVE = {}; ledgerInit(SAVE); itemLedgerInit(SAVE);
  ledgerMerge(SAVE, clone(payload)); itemLedgerMerge(SAVE, clone(payload));
  const before = JSON.stringify([SAVE.coinLedger.earned[idA], SAVE.coinLedger.spent[idA], SAVE.itemLedger.revive.earned[idA], SAVE.itemLedger.revive.spent[idA]]);
  addCoins(10); useItem('revive');
  const idB = deviceId();
  const after = JSON.stringify([SAVE.coinLedger.earned[idA], SAVE.coinLedger.spent[idA], SAVE.itemLedger.revive.earned[idA], SAVE.itemLedger.revive.spent[idA]]);
  out.L3 = { differ: idA !== idB, storedB: stB.store.bt_device_id === idB, aUnchanged: before === after,
    newOnB: SAVE.coinLedger.earned[idB] === 10 && SAVE.itemLedger.revive.spent[idB] === 1,
    coins: SAVE.coins, revive: SAVE.items.revive }; }

console.log(JSON.stringify(out));
''';

void main() {
  final path = Platform.environment['BT_HTML'] ?? 'assets/www/index.html';
  final html = File(path).readAsStringSync();
  String fnBody(String sig) {
    final i = html.indexOf(sig);
    expect(i, greaterThanOrEqualTo(0), reason: sig);
    return html.substring(i, html.indexOf('\n}', i));
  }

  group('기기 ID 배선 (#164 L4)', () {
    test('L4 load()·mergeCloud()는 기기 ID를 읽거나 쓰지 않는다', () {
      for (final sig in ['function load()', 'function mergeCloud(']) {
        final b = fnBody(sig);
        for (final w in ['deviceId', 'DEVICE_ID_KEY', 'bt_device_id', '_deviceId']) {
          expect(b, isNot(contains(w)), reason: '$sig 안에 $w');
        }
      }
    });

    test('L4 SAVE에 기기 ID 필드를 두는 코드가 없다', () {
      expect(RegExp(r'SAVE\.(deviceId|dev|device|bt_device_id)\b').hasMatch(html), isFalse);
      expect(RegExp(r'''SAVE\[\s*['"](deviceId|dev|device|bt_device_id)['"]''').hasMatch(html), isFalse);
      // 기기 ID 사용처는 장부 래퍼 4개뿐(ID가 원장 키로만 쓰인다)
      final uses = RegExp(r'(?<!function )\bdeviceId\(\)').allMatches(html).length;
      final wrappers = RegExp(r'^function (addCoins|spendCoins|addItem|useItem)\(.*deviceId\(\)', multiLine: true)
          .allMatches(html)
          .length;
      expect(wrappers, 4);
      expect(uses, wrappers, reason: '장부 래퍼 밖에서 deviceId()를 부르는 곳이 생김');
    });
  });

  group('기기 ID 동작 (node, #164 D1~D9·L1·L3)', () {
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
      final b = html.indexOf('// #154-LEDGER-BEGIN'), e = html.indexOf('// #154-LEDGER-END');
      final d = html.indexOf("const DEVICE_ID_KEY = 'bt_device_id'");
      final de = html.indexOf('let SAVE = load();', d);
      expect([b, e, d, de].every((x) => x >= 0), isTrue);
      // let _deviceId를 var로 바꿔 시나리오에서 캐시를 초기화할 수 있게 한다(동작은 같음).
      final dev = html.substring(d, de).replaceFirst('let _deviceId', 'var _deviceId');
      final code = '${html.substring(b, e)}$dev\nvar SAVE = {};\n$_scenarios';
      final dir = Directory.systemTemp.createTempSync('bt_device_id_');
      final f = File('${dir.path}/device_id.js')..writeAsStringSync(code);
      final p = Process.runSync('node', [f.path]);
      dir.deleteSync(recursive: true);
      expect(p.exitCode, 0, reason: '${p.stderr}');
      r = jsonDecode((p.stdout as String).trim()) as Map<String, dynamic>;
    });

    test('D1 구 형식 ID가 있으면 그대로 쓰고 다시 저장하지 않는다', () {
      expect(r['D1'], {'same': true, 'sets': 0, 'kept': true});
    }, skip: skip);

    test('D2 지금 형식 ID도 그대로, 저장 0회', () {
      expect(r['D2'], {'same': true, 'sets': 0});
    }, skip: skip);

    test('D3 저장값이 없으면 새로 만들어 1회 저장(형식·끝 8자)', () {
      final d = r['D3'];
      expect(d['fmt'], isTrue, reason: d['id']);
      expect(d['tail8'], isTrue);
      expect(d['sets'], 1);
      expect(d['persisted'], isTrue);
      expect(d['stable'], isTrue);
    }, skip: skip);

    test('D4 비정상 저장값은 새로 만들어 덮어쓴다', () {
      final m = r['D4'] as Map<String, dynamic>;
      expect(m.length, 7);
      m.forEach((k, v) => expect(v, {'replaced': true, 'sets': 1, 'saved': true}, reason: k));
    }, skip: skip);

    test('D5 crypto가 없으면 Math.random 폴백 8자', () {
      expect(RegExp(r'^[a-z0-9]{8}$').hasMatch(r['D5'] as String), isTrue);
    }, skip: skip);

    test('D6 getRandomValues가 예외를 던져도 밖으로 안 나오고 8자', () {
      expect(r['D6']['threw'], isFalse);
      expect(RegExp(r'^[a-z0-9]{8}$').hasMatch(r['D6']['v'] as String), isTrue);
    }, skip: skip);

    test('D7 crypto가 있으면 getRandomValues 값을 실제로 쓴다(Math.random 퇴행 시 실패)', () {
      final d = r['D7'];
      expect(d['calls'], greaterThanOrEqualTo(2)); // _deviceRand8 1회 + deviceId 1회
      // spy가 모두 35를 돌려주면 base36 'z' 8자 — Math.random 경로면 이렇게 나올 확률은 36^-8
      expect(d['v'], 'zzzzzzzz');
      expect(d['idTail'], 'zzzzzzzz');
    }, skip: skip);

    test('D8 localStorage 예외에도 멈추지 않고 세션 동안 같은 ID', () {
      expect(r['D8'], {'threw': false, 'fmt': true, 'stable': true});
    }, skip: skip);

    test('D9 무작위 8자 2,000개 중복 0', () => expect(r['D9'], 2000), skip: skip);

    test('L1 SAVE JSON에서 기기 ID는 원장 4종의 키로만 나타난다(수량 보존)', () {
      final l = r['L1'];
      expect(l['leaks'], isEmpty);
      expect(l['usedAsKey'], isTrue);
      expect(l['coins'], 120); // 50(legacy) + 100 − 30
      expect(l['items'], [0, 1, 2]); // 부활 1−1, 보호막 +1, 부스터 +3−1
      expect([l['detectsValue'], l['detectsNested'], l['detectsWrongKey']], [true, true, true],
          reason: '유출 검사기가 위반을 못 잡음');
    }, skip: skip);

    test('L3 클라우드 복원한 새 기기는 다른 ID, 기존 기기 항목은 불변', () {
      expect(r['L3'], {
        'differ': true, 'storedB': true, 'aUnchanged': true, 'newOnB': true,
        'coins': 160, 'revive': 0, // 200−50+10, 부활 2−1−1
      });
    }, skip: skip);
  });
}
