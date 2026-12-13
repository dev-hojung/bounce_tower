import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// ───────────── #368 19시 출석 알림: 받은 날 제외 ─────────────

/// 19시 출석 알림을 미리 예약하는 일수. id `kDailyIdBase` ~ `+kDailyDays-1`.
/// iOS 대기 알림 한도(64개, 추정)보다 훨씬 작다: 14 + id 2 + id 3 = 16.
const int kDailyDays = 14;
const int kDailyIdBase = 100;
const int kDailyHour = 19;

/// 구버전(#368 이전)의 매일 반복 출석 알림 id. 업데이트 후 첫 실행에 반드시 취소.
const int kLegacyDailyId = 1;

/// 웹이 보낸 마지막 출석일(`SAVE.daily.last`)을 저장하는 SharedPreferences 키.
const String kDailyLastKey = 'bt_daily_last';

String _pad2(int n) => n < 10 ? '0$n' : '$n';

/// 웹 `normDay()`와 같은 규칙. `2026-1-5` → `2026-01-05`, 그 밖의 형식은 null.
String? normalizeDayKey(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(v);
  if (m == null) return null;
  return '${m[1]}-${_pad2(int.parse(m[2]!))}-${_pad2(int.parse(m[3]!))}';
}

/// 로컬 날짜 키 `YYYY-MM-DD` (웹 `dayKeyOf`와 같은 형식).
String dayKeyOfTz(tz.TZDateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_pad2(d.month)}-${_pad2(d.day)}';

/// 19시 출석 알림을 보낼 시각 목록 (#368 PRD F1).
///
/// - 첫 후보는 오늘 [hour]시, 그 시각이 [now] 이전이거나 같으면 내일부터.
/// - 첫 후보부터 연속 [days]일 중 로컬 날짜 키가 [lastClaimed] 이하인 날은 뺀다
///   (웹 가드 날짜는 로컬 날짜보다 앞설 수만 있으므로, 그날은 웹도 받기를 막는다).
///   결과가 [days]개보다 적을 수 있다(창을 늘려 채우지 않음).
/// - [lastClaimed]가 null·형식 오류면 아무 날도 빼지 않는다.
/// - DST 전환일에도 [hour]시를 지키도록 날짜마다 새로 만든다(Duration 누적 금지).
List<tz.TZDateTime> dailyReminderSlots({
  required tz.TZDateTime now,
  required String? lastClaimed,
  int hour = kDailyHour,
  int days = kDailyDays,
}) {
  final last = normalizeDayKey(lastClaimed);
  final loc = now.location;
  var first = 0;
  if (!tz.TZDateTime(loc, now.year, now.month, now.day, hour).isAfter(now)) {
    first = 1;
  }
  final out = <tz.TZDateTime>[];
  for (var i = first; i < first + days; i++) {
    final d = tz.TZDateTime(loc, now.year, now.month, now.day + i, hour);
    if (last != null && dayKeyOfTz(d).compareTo(last) <= 0) continue;
    out.add(d);
  }
  return out;
}

/// 로컬 알림(서버 없이 기기에서 예약). 리텐션용 — 출석/복귀 유도.
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// 플러그인·타임존 준비. **권한은 요청하지 않는다.**
  ///
  /// 앱 시작 직후에 ATT와 알림 권한 팝업이 연달아 뜨면 양쪽 승인률이 모두
  /// 떨어진다. 권한은 사용자가 "받을 게 있다"고 인지한 시점(첫 보상 수령
  /// 직후)에 [requestPermission]으로 따로 요청한다.
  ///
  /// 예약(zonedSchedule) 자체는 권한과 무관하게 성공하며, 권한이 없으면
  /// 표시만 되지 않는다. 그래서 시작 시 예약은 그대로 해둔다.
  static Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {/* 실패 시 UTC 유지 */}

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
        settings: const InitializationSettings(android: android, iOS: ios));

    _ready = true;
  }

  /// 알림 권한 요청 (iOS / Android 13+). 첫 보상 수령 직후에 호출한다.
  /// 반환값은 허용 여부(플랫폼이 답을 안 주면 false).
  static Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final ios = await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
      final android = await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      return ios ?? android ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 알림 문구 언어: 기기 언어가 한국어면 한국어, 그 밖에는 영어(기본).
  /// 웹(index.html)의 LANG 판정과 같은 규칙.
  static bool isKorean(Locale locale) => locale.languageCode == 'ko';
  static String _t(String en, String ko) =>
      isKorean(PlatformDispatcher.instance.locale) ? ko : en;

  static NotificationDetails get _details => NotificationDetails(
        android: AndroidNotificationDetails(
          'bt_reminders',
          _t('Reminders', '리마인더'),
          channelDescription:
              _t('Daily reward and comeback reminders', '출석·복귀 알림'),
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: const DarwinNotificationDetails(),
      );

  /// 앱 실행 때마다 호출: 기존 예약을 갱신(복귀 타이머 리셋).
  static Future<void> scheduleReminders() async {
    if (!_ready) return;
    await _serial(_scheduleAll);
  }

  // #368 예약 작업(시작 시 전체 예약 · dailyClaimed 재예약)은 한 줄로 직렬화한다.
  // 취소·예약이 플랫폼 호출 여러 번이라(에뮬레이터 실측 ~2초) 두 호출이 겹치면
  // 옛 날짜 기준 예약이 뒤에 끼어들어 받은 날 알림이 남거나 같은 날이 중복될 수 있다.
  static Future<void> _queue = Future<void>.value();
  static Future<T> _serial<T>(Future<T> Function() task) {
    final r = _queue.then((_) => task());
    _queue = r.then<void>((_) {}, onError: (_) {});
    return r;
  }

  static Future<void> _scheduleAll() async {
    await _plugin.cancelAll(); // 구버전 반복 id 1(kLegacyDailyId)도 여기서 지워진다(AC6)

    // #368 저녁 7시 출석 리마인더 — 앞으로 14일 단발 예약, 이미 받은 날은 제외.
    // 저장값(bt_daily_last)을 읽으므로 웹이 로드되기 전에 다시 예약해도
    // 이미 받은 당일 알림이 되살아나지 않는다(AC4).
    await _scheduleDaily(await _loadLastClaimed());

    // 2일 미접속 시 복귀 유도 (앱 켤 때마다 리셋됨)
    await _plugin.zonedSchedule(
      id: 2,
      title: _t('The tower is waiting for you 🗼', '타워가 당신을 기다려요 🗼'),
      body: _t('Ready to beat your BEST score?', 'BEST 점수를 갱신해볼까요?'),
      scheduledDate: tz.TZDateTime.now(tz.local).add(const Duration(days: 2)),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );

    // 주간 미션 마감 임박 — 일요일 저녁 8시 (주간 리셋은 웹의 weekStr() 기준)
    await _plugin.zonedSchedule(
      id: 3,
      title: _t('Weekly missions end soon! ⏰', '주간 미션 마감 임박! ⏰'),
      body: _t("Claim this week's rewards before they're gone.",
          '이번 주 보상을 놓치기 전에 받아가세요.'),
      scheduledDate: _nextWeekdayHour(DateTime.sunday, 20),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
    );
  }

  /// 웹이 출석을 받았거나(지급 직후), 시작·클라우드 병합 뒤 `SAVE.daily.last`를
  /// 알려줄 때 호출한다 — 브리지 `dailyClaimed`(docs/bridge.md).
  ///
  /// 값이 유효하지 않으면 아무것도 바꾸지 않고 false. 유효하면 저장하고
  /// 출석 알림(id 100~113)**만** 다시 예약한다. id 2(복귀 +2일)·id 3(주간)은
  /// 건드리지 않는다(cancelAll 금지 — 복귀 타이머가 리셋되면 안 됨).
  static Future<bool> onDailyClaimed(Object? dayKey) async {
    final key = normalizeDayKey(dayKey);
    if (key == null) return false;
    return _serial(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        // 시작 동기화처럼 저장값과 같으면 시작 때 이미 이 값으로 예약했으므로 건너뛴다.
        if (prefs.getString(kDailyLastKey) == key) return true;
        await prefs.setString(kDailyLastKey, key);
      } catch (_) {
        return false;
      }
      if (!_ready) return true; // init 실패: 저장만(다음 시작 때 반영)
      try {
        await _cancelDaily();
        await _scheduleDaily(key);
      } catch (_) {
        /* 알림 실패는 게임 동작에 영향 없음 */
      }
      return true;
    });
  }

  static Future<String?> _loadLastClaimed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return normalizeDayKey(prefs.getString(kDailyLastKey));
    } catch (_) {
      return null;
    }
  }

  static Future<void> _cancelDaily() async {
    await _plugin.cancel(id: kLegacyDailyId);
    for (var i = 0; i < kDailyDays; i++) {
      await _plugin.cancel(id: kDailyIdBase + i);
    }
  }

  static Future<void> _scheduleDaily(String? lastClaimed) async {
    final slots = dailyReminderSlots(
      now: tz.TZDateTime.now(tz.local),
      lastClaimed: lastClaimed,
    );
    for (var i = 0; i < slots.length; i++) {
      await _plugin.zonedSchedule(
        id: kDailyIdBase + i,
        title: _t('Your daily reward is here 🎁', '오늘의 출석 보상이 도착했어요 🎁'),
        body: _t('Claim your streak bonus!', '연속 출석 보너스를 받아가세요!'),
        scheduledDate: slots[i],
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    if (kDebugMode) {
      debugPrint(
        '[bt_notif] daily last=$lastClaimed slots='
        '${slots.map((d) => d.toIso8601String()).join(',')}',
      );
    }
  }

  /// 디버그 빌드 시험용: 대기 중 알림 목록을 로그로 남긴다(#368 에뮬레이터 증빙).
  static Future<void> debugDumpPending(String tag) async {
    if (!kDebugMode || !_ready) return;
    try {
      final p = await _plugin.pendingNotificationRequests();
      final ids = p.map((r) => r.id).toList()..sort();
      debugPrint('[bt_notif] pending($tag) n=${p.length} ids=$ids');
    } catch (_) {}
  }

  static tz.TZDateTime _nextInstanceOfHour(int hour) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour);
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  /// 다음 [weekday](DateTime.monday~sunday) [hour]시. 오늘이 해당 요일이고
  /// 아직 시각 전이면 오늘로 잡힌다.
  static tz.TZDateTime _nextWeekdayHour(int weekday, int hour) {
    var d = _nextInstanceOfHour(hour);
    while (d.weekday != weekday) {
      d = d.add(const Duration(days: 1));
    }
    return d;
  }
}
