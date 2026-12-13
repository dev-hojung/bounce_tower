// #368 19시 출석 알림 — 이미 받은 날 제외(PRD D1·F1, AC10·AC11·AC14).
// 순수 함수 dailyReminderSlots / normalizeDayKey 와 브리지·웹 배선(문자열)을 검증한다.
import 'dart:io';

import 'package:bounce_tower/notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  tzdata.initializeTimeZones();
  final seoul = tz.getLocation('Asia/Seoul');
  final ny = tz.getLocation('America/New_York');
  tz.TZDateTime at(tz.Location l, int y, int m, int d, int h, [int mi = 0]) =>
      tz.TZDateTime(l, y, m, d, h, mi);
  List<String> keys(List<tz.TZDateTime> s) => s.map(dayKeyOfTz).toList();

  group('normalizeDayKey (웹 normDay와 같은 규칙, AC11)', () {
    test('정상·0 채움', () {
      expect(normalizeDayKey('2026-12-13'), '2026-12-13');
      expect(normalizeDayKey('2026-1-5'), '2026-01-05');
    });
    test('깨진 값은 null', () {
      for (final v in <Object?>[
        null,
        '',
        '2026/12/13',
        '20261213',
        'abc',
        20261213,
        ' 2026-12-13',
        '2026-12-13T00:00',
        {'last': '2026-12-13'},
      ]) {
        expect(normalizeDayKey(v), isNull, reason: '$v');
      }
    });
  });

  group('dailyReminderSlots (D1 표 S1~S7, AC10)', () {
    test('S7 last 없음 → 오늘 19시부터 14일, 모두 19시', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 10),
        lastClaimed: null,
      );
      expect(s.length, kDailyDays);
      expect(dayKeyOfTz(s.first), '2026-12-13');
      expect(dayKeyOfTz(s.last), '2026-12-26');
      expect(s.every((d) => d.hour == 19 && d.minute == 0), isTrue);
      // 깨진 last도 같은 결과(아무 날도 빼지 않음)
      expect(
        keys(
          dailyReminderSlots(
            now: at(seoul, 2026, 12, 13, 10),
            lastClaimed: '2026/12/13',
          ),
        ),
        keys(s),
      );
    });

    test('S1 18시에 오늘 받음 → 오늘 없음, 내일부터 13개 (AC1·AC14)', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 18),
        lastClaimed: '2026-12-13',
      );
      expect(dayKeyOfTz(s.first), '2026-12-14');
      expect(s.length, kDailyDays - 1);
      expect(keys(s), isNot(contains('2026-12-13')));
    });

    test('AC2 받지 않음(어제 받음) → 오늘 19시 포함', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 18, 59),
        lastClaimed: '2026-12-12',
      );
      expect(dayKeyOfTz(s.first), '2026-12-13');
      expect(s.length, kDailyDays);
    });

    test('S2·AC3 19시 이후 → 첫 항목은 내일', () {
      for (final last in ['2026-12-13', '2026-12-12', null]) {
        final s = dailyReminderSlots(
          now: at(seoul, 2026, 12, 13, 21),
          lastClaimed: last,
        );
        expect(dayKeyOfTz(s.first), '2026-12-14', reason: '$last');
        expect(s.length, kDailyDays);
      }
      // 정각 19:00은 "지난 것"으로 본다(같으면 내일부터)
      final e = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 19),
        lastClaimed: null,
      );
      expect(dayKeyOfTz(e.first), '2026-12-14');
    });

    test('S3 23:59에 받고 00:01에 엶 → 오늘(L) 19시 예약', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 14, 0, 1),
        lastClaimed: '2026-12-13',
      );
      expect(dayKeyOfTz(s.first), '2026-12-14');
      expect(s.length, kDailyDays);
    });

    test('S4 시계 역행으로 가드 G=L+3에서 받음 → L..G 없음, G+1부터', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 9),
        lastClaimed: '2026-12-16',
      );
      expect(dayKeyOfTz(s.first), '2026-12-17');
      expect(s.length, kDailyDays - 4);
    });

    test('S5 서쪽 이동(tz_back) G=L+1 → 로컬 L일 없음', () {
      final s = dailyReminderSlots(
        now: at(ny, 2026, 12, 13, 8),
        lastClaimed: '2026-12-14',
      );
      expect(keys(s).take(1), ['2026-12-15']);
      expect(s.every((d) => d.location == ny && d.hour == 19), isTrue);
    });

    test('S6 동쪽 이동으로 로컬이 L+1 → L+1 19시 예약', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 14, 7),
        lastClaimed: '2026-12-13',
      );
      expect(dayKeyOfTz(s.first), '2026-12-14');
    });

    test('창 전체가 last 이하면 빈 목록', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 13, 9),
        lastClaimed: '2027-01-30',
      );
      expect(s, isEmpty);
    });

    test('월·연 경계', () {
      final s = dailyReminderSlots(
        now: at(seoul, 2026, 12, 25, 20),
        lastClaimed: '2026-12-25',
      );
      expect(keys(s).take(8), [
        '2026-12-26',
        '2026-12-27',
        '2026-12-28',
        '2026-12-29',
        '2026-12-30',
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
      ]);
    });

    test('DST 전환일(뉴욕 2027-03-14, 2027-11-07)에도 19:00 유지', () {
      for (final start in [at(ny, 2027, 3, 10, 9), at(ny, 2027, 11, 3, 9)]) {
        final s = dailyReminderSlots(now: start, lastClaimed: null);
        expect(
          s.every((d) => d.hour == 19 && d.minute == 0),
          isTrue,
          reason: s.map((d) => d.toIso8601String()).join(','),
        );
        expect(keys(s).toSet().length, s.length); // 날짜 중복·누락 없음
      }
    });

    test('id 범위가 id 2·3과 겹치지 않고 최대 16개 (AC14)', () {
      expect(kDailyIdBase, greaterThan(3));
      expect(kDailyIdBase + kDailyDays - 1, lessThan(1000));
      expect(kDailyDays + 2, lessThanOrEqualTo(64));
    });
  });

  group('배선 (문자열 검사)', () {
    final dart = File('lib/notifications.dart').readAsStringSync();
    final main = File('lib/main.dart').readAsStringSync();
    final html = File('assets/www/index.html').readAsStringSync();

    test('id 1 매일 반복 예약 제거, 출석 알림 문구·채널·inexact 유지 (AC6·AC9)', () {
      expect(dart, isNot(contains('id: 1,')));
      expect(dart, contains("'오늘의 출석 보상이 도착했어요 🎁'"));
      expect(dart, contains("'Your daily reward is here 🎁'"));
      expect(dart, contains("'bt_reminders'"));
      // id 2·3은 그대로
      expect(dart, contains('id: 2,'));
      expect(dart, contains('id: 3,'));
      expect(dart, contains('DateTimeComponents.dayOfWeekAndTime'));
    });

    test('onDailyClaimed는 cancelAll을 쓰지 않는다 (AC8)', () {
      final i = dart.indexOf('static Future<bool> onDailyClaimed');
      final body = dart.substring(i, dart.indexOf('\n  }\n', i));
      expect(body, isNot(contains('cancelAll')));
      expect(body, contains('_cancelDaily()'));
      // 시작 예약과 재예약은 직렬화(겹치면 옛 날짜 예약이 끼어듦)
      expect(body, contains('_serial('));
      expect(dart, contains('await _serial(_scheduleAll);'));
    });

    test('브리지 핸들러 dailyClaimed 등록', () {
      expect(main, contains("handlerName: 'dailyClaimed'"));
      expect(main, contains('NotificationService.onDailyClaimed'));
    });

    test('웹: 지급 직후·cloudResync에서 notifyDailyClaimed 호출', () {
      final c = html.indexOf(r"$('claimDaily').onclick");
      final claim = html.substring(c, html.indexOf('\n};', c));
      expect(claim, contains('notifyDailyClaimed();'));
      expect(
        claim.indexOf('save();'),
        lessThan(claim.indexOf('notifyDailyClaimed();')),
      );
      final r = html.indexOf('async function cloudResync()');
      final resync = html.substring(r, html.indexOf('\n}', r));
      expect(resync, contains('notifyDailyClaimed();'));
      expect(
        resync.indexOf('mergeCloud(cloud)'),
        lessThan(resync.indexOf('notifyDailyClaimed();')),
      );
      expect(html, contains("callHandler('dailyClaimed', k)"));
    });
  });
}
