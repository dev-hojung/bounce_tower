// #367 출석 연속일수 — 표시=지급(D1), 7일 완주 당일 표시(D2), 클라우드 (last, streak) 쌍 병합(D3).
// index.html의 날짜 함수(pad2~prevDayKey)와 `// #367-DAILY-BEGIN` ~ `// #367-DAILY-END` 블록(순수 함수)을
// 잘라 node로 실행한다. node가 없으면 동작 검사만 건너뛰고 배선(문자열) 검사는 항상 돈다.
// 화면 흐름(AC1~AC18, 시계 조작)은 tool/webtest/daily_streak_flow.mjs가 헤드리스 Chrome으로 검증한다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _scenarios = r'''
const out = {};
const T = '2026-12-13', Y = '2026-12-12', D3 = '2026-12-10', F = '2026-12-18';
out.eff = [
  dailyEffStreak({ last: T, streak: 4 }, T),
  dailyEffStreak({ last: Y, streak: 4 }, T),
  dailyEffStreak({ last: D3, streak: 5 }, T),
  dailyEffStreak({ last: '', streak: 9 }, T),
  dailyEffStreak({ last: F, streak: 3 }, T),          // 시계 앞당김 선수령(잠김) 중에도 연속 유지
  dailyEffStreak({ last: '2026-12-1', streak: 2 }, '2026-12-02'),   // 구 형식
  dailyEffStreak({ last: Y, streak: -3 }, T),
  dailyEffStreak(null, T),
  dailyEffStreak({ last: '2026-02-28', streak: 2 }, '2026-03-01'),  // 월 경계
];
const L = { last: Y, streak: 3 };
const m = c => JSON.stringify(dailyMerge(L, c, T));
out.merge = {
  newer: m({ last: T, streak: 1 }),
  older: m({ last: D3, streak: 30 }),
  sameBigger: m({ last: Y, streak: 5 }),
  sameSmaller: m({ last: Y, streak: 1 }),
  future: m({ last: F, streak: 30 }),
  bad: [null, 'x', 7, {}, { last: 'abc', streak: 1 }, { last: T, streak: -1 }, { last: T, streak: 1.5 }, { last: T }].map(m),
  fromEmpty: JSON.stringify(dailyMerge({ last: '', streak: 0 }, { last: T, streak: 4 }, T)),
  oldFmt: JSON.stringify(dailyMerge({ last: '', streak: 0 }, { last: '2026-12-1', streak: 2 }, T)),
};
console.log(JSON.stringify(out));
''';

void main() {
  final html = File('assets/www/index.html').readAsStringSync();
  String block(String start, String end) {
    final i = html.indexOf(start);
    expect(i, greaterThanOrEqualTo(0), reason: start);
    return html.substring(i, html.indexOf(end, i));
  }

  group('출석 배선', () {
    test('표시·지급이 같은 함수(dailyEffStreak)를 쓴다', () {
      final r = block('function renderDaily()', '\n}');
      expect(r, contains('dailyEffStreak(SAVE.daily, dk)'));
      expect(
        r,
        contains('const fullWeek = !canClaim && streak > 0 && todayIdx === 0;'),
      );
      expect(r, contains('const claimed = fullWeek || i < todayIdx'));
      final c = block("\$('claimDaily').onclick", '\n};');
      expect(c, contains('if (SAVE.daily.last >= dk) return;'));
      expect(
        c,
        contains('SAVE.daily.streak = dailyEffStreak(SAVE.daily, dk);'),
      );
      expect(c, contains('DAILY_REWARDS[SAVE.daily.streak % 7]'));
    });

    test('mergeCloud가 daily를 쌍으로 병합(max 병합 없음)', () {
      final m = block('function mergeCloud(', '\n}');
      expect(
        m,
        contains(
          'SAVE.daily = dailyMerge(SAVE.daily, c.daily, currentDayKey());',
        ),
      );
      expect(m, isNot(contains('_maxNum(SAVE.daily')));
    });

    test('출석 보상 수치 불변', () {
      final d = block('const DAILY_REWARDS = [', '];');
      for (final s in [
        '{ coin: 30 }',
        '{ coin: 50 }',
        '{ coin: 80 }',
        "{ item: 'booster' }",
        '{ coin: 120 }',
        "{ item: 'shield' }",
        '{ coin: 300 }',
      ]) {
        expect(d, contains(s));
      }
    });
  });

  group('출석 순수 함수 (node)', () {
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
      final dates = block('function pad2(', 'function weekOfKey(');
      final code = dates + _scenarios;
      final dir = Directory.systemTemp.createTempSync('bt_daily_');
      final f = File('${dir.path}/daily.js')..writeAsStringSync(code);
      final p = Process.runSync('node', [f.path]);
      dir.deleteSync(recursive: true);
      expect(p.exitCode, 0, reason: '${p.stderr}');
      r = jsonDecode((p.stdout as String).trim()) as Map<String, dynamic>;
    });

    test('표시용 연속일수: 오늘·어제·미래는 유지, 끊김·빈 값·깨진 값은 0', () {
      expect(r['eff'], [4, 4, 0, 0, 3, 2, 0, 0, 2]);
    }, skip: hasNode ? false : 'node 없음');

    test(
      '클라우드 병합: last 늦은 쌍 채택, 값 섞임 없음, 미래·깨진 값 무시',
      () {
        final m = r['merge'] as Map<String, dynamic>;
        const local = '{"last":"2026-12-12","streak":3}';
        expect(m['newer'], '{"last":"2026-12-13","streak":1}');
        expect(m['older'], local);
        expect(m['sameBigger'], '{"last":"2026-12-12","streak":5}');
        expect(m['sameSmaller'], local);
        expect(m['future'], local);
        expect(m['bad'], List.filled(8, local));
        expect(m['fromEmpty'], '{"last":"2026-12-13","streak":4}');
        expect(m['oldFmt'], '{"last":"2026-12-01","streak":2}');
      },
      skip: hasNode ? false : 'node 없음',
    );
  });
}
