// #164 (#155 QA 중간) — 코인·소모품·원장을 장부 함수 밖에서 직접 대입·증감하는 코드가 없는지 확장 검사.
// 검사식 W2~W8은 PRD §3.2 G2~G7(+SAVE 인자 전달)과 같고, 양성·음성 대조 샘플로 검사식 자체도 확인한다.
// 허용 예외: `// #154-LEDGER-BEGIN` ~ `// #154-LEDGER-END` 블록(장부 함수), load()의 `s.*` 기본값(SAVE 접두사가
// 아니라 걸리지 않음), `let SAVE = load();`. 주석 줄(`//`로 시작)은 검사에서 뺀다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _id = r'[A-Za-z_$][A-Za-z0-9_$]*';
// 대입·증감 연산자. `==`·`===`·`=>`·`<=`·`>=`·`!=`는 제외.
const _assign = r'(?<![=!<>])([-+*/%]?=(?![=>])|\+\+|--)';

final Map<String, RegExp> guards = {
  // G2 뒤에 붙는 대입·증감: SAVE.coins = / SAVE.items.revive-- / SAVE.items['shield'] -= 1
  'W2': RegExp(r'SAVE\.(coins|boosterRuns|items(\.' + _id + r'|\[[^\]]+\])?)\s*' + _assign),
  // G3 앞에 붙는 증감: --SAVE.boosterRuns
  'W3': RegExp(r'(\+\+|--)\s*SAVE\.(coins|boosterRuns|items)\b'),
  // G4 대괄호 문자열 접근(읽기 포함 전면 금지): SAVE['coins']
  'W4': RegExp(r'''SAVE\[\s*['"`](coins|boosterRuns|items|coinLedger|itemLedger)['"`]'''),
  // G5 원장 필드 직접 변경(장부 블록 밖): SAVE.coinLedger.earned[x] = 1
  'W5': RegExp(r'SAVE\.(coinLedger|itemLedger)\b[^;]*?' + _assign),
  // G6 우회: Object.assign(SAVE…) / delete SAVE.x / SAVE 재대입 / 구조분해로 SAVE 필드에 대입
  'W6': RegExp(r'Object\.assign\(\s*SAVE\b'
      r'|delete\s+SAVE(\.|\[)'
      r'|(?<![\w$.])SAVE\s*=(?![=>])'
      r'|[\[{,:]\s*SAVE\.(coins|boosterRuns|items|coinLedger|itemLedger)\b[^=;]*[\]}]\s*=(?![=>])'),
  // G7 별칭: SAVE 자체나 SAVE.items/원장 객체를 변수에 담음(필드 값 읽기 `SAVE.items.revive || 0`은 제외)
  'W7': RegExp(r'(const|let|var)\s+' + _id + r'\s*=\s*SAVE(\.(items|coinLedger|itemLedger))?\s*(;|,|\)|$)'),
  // W8 SAVE를 인자로 넘기는 곳(장부 함수·직렬화·cloudSave만 허용 — 아래 허용 목록으로 거름)
  'W8': RegExp('($_id|\\))\\s*\\(\\s*(\'[^\']*\'\\s*,\\s*)?SAVE\\s*[,)]'),
};

// W8 허용: 장부 함수, JSON 직렬화, cloudSave 전송
final w8Allowed = RegExp(
    r'\b(ledgerAdd|ledgerSpend|itemAdd|itemUse|ledgerMerge|itemLedgerMerge|stringify)\s*\(\s*SAVE\b'
    r"|callHandler\('cloudSave',\s*SAVE\)");

bool isViolation(String line) {
  for (final e in guards.entries) {
    if (!e.value.hasMatch(line)) continue;
    if (e.key == 'W6' && line.trim() == 'let SAVE = load();') continue;
    if (e.key == 'W8') {
      final stripped = line.replaceAll(w8Allowed, '');
      if (!guards['W8']!.hasMatch(stripped)) continue;
    }
    return true;
  }
  return false;
}

void main() {
  final html = File(Platform.environment['BT_HTML'] ?? 'assets/www/index.html').readAsStringSync();
  const begin = '// #154-LEDGER-BEGIN', end = '// #154-LEDGER-END';

  test('검사식 양성 대조: 위반 샘플을 모두 잡는다', () {
    const bad = [
      'SAVE.items.revive--',
      "SAVE.items['shield'] -= 1",
      '--SAVE.boosterRuns',
      'SAVE.coins = 0',
      "SAVE['coins'] += 5",
      'Object.assign(SAVE, {coins: 9})',
      'delete SAVE.items.revive',
      'SAVE.coinLedger.earned[x] = 1',
      'const it = SAVE.items;',
      // 추가 샘플
      'SAVE.items[k]++',
      'SAVE.boosterRuns += BOOSTER_PACK_RUNS;',
      'SAVE.items = { revive: 9 };',
      'SAVE.itemLedger.revive.spent.dA -= 1',
      '[SAVE.coins] = [5];',
      '({ a: SAVE.items.revive } = o);',
      'SAVE = {};',
      'const s = SAVE;',
      'resetAll(SAVE);',
      'x.foo(SAVE, 1)',
    ];
    final missed = bad.where((l) => !isViolation(l)).toList();
    expect(missed, isEmpty, reason: '못 잡은 위반: $missed');
  });

  test('검사식 음성 대조: 읽기는 잡지 않는다', () {
    const ok = [
      'SAVE.items.shield > 0',
      'SAVE.coins === 0',
      'const rv = SAVE.items.revive || 0;',
      'if (SAVE.coins >= price) return 1;',
      "const have = it.id === 'booster' ? SAVE.boosterRuns + L(' runs', '판') : (SAVE.items[it.id] || 0);",
      "logEv('shop_buy', { balance_after: SAVE.coins });",
      'Object.keys(SAVE.itemLedger).forEach(k => f(k));',
      'SAVE.coins !== x',
      'SAVE.coins <= 3',
      'let SAVE = load();',
      'function addCoins(n) { return ledgerAdd(SAVE, deviceId(), n); }',
      'localStorage.setItem(SAVE_KEY, JSON.stringify(SAVE));',
      "try { window.flutter_inappwebview.callHandler('cloudSave', SAVE); } catch (e) {}",
      '  itemLedgerMerge(SAVE, c);',
    ];
    final wrong = ok.where(isViolation).toList();
    expect(wrong, isEmpty, reason: '읽기를 위반으로 잡음: $wrong');
  });

  test('index.html: 장부 함수 밖 직접 대입·증감·우회·별칭 0건 (W2~W8)', () {
    final b = html.indexOf(begin), e = html.indexOf(end);
    expect(b, greaterThanOrEqualTo(0));
    expect(e, greaterThan(b));
    final outside = html.substring(0, b) + html.substring(e);
    final lines = outside.split('\n');
    final hits = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l.trimLeft().startsWith('//')) continue;
      if (isViolation(l)) hits.add(l.trim());
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
    // 검사 대상이 실제로 읽기 지점을 포함하는지(빈 문자열 검사 방지)
    expect(RegExp(r'SAVE\.(coins|boosterRuns|items)').allMatches(outside).length, greaterThan(5));
  });

  test('장부 블록 밖에서 SAVE 원장 필드를 아예 건드리지 않는다(읽기 포함)', () {
    final b = html.indexOf(begin), e = html.indexOf(end);
    final outside = (html.substring(0, b) + html.substring(e)).split('\n').where((l) => !l.trimLeft().startsWith('//'));
    final refs = outside.where((l) => RegExp(r'SAVE\.(coinLedger|itemLedger)\b').hasMatch(l)).toList();
    expect(refs, isEmpty, reason: refs.join('\n'));
  });
}
