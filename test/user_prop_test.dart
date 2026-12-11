// #338 사용자 속성 브리지(setUserProp) 허용 목록 + 웹 배선 정적 검사.
// 웹 동작(호출 횟수·상점 퍼널)은 tool/webtest/v338_flow.mjs가 헤드리스 Chrome으로 검증한다.
import 'dart:io';

import 'package:bounce_tower/analytics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool ok(Object? n, Object? v) => AnalyticsService.isAllowedUserProp(n, v);

  test('허용: dm_variant = v1 / v2', () {
    expect(ok('dm_variant', 'v1'), isTrue);
    expect(ok('dm_variant', 'v2'), isTrue);
  });

  test('거부: 목록 밖 이름·값·타입', () {
    expect(ok('dm_variant', 'v3'), isFalse);
    expect(ok('dm_variant', 'V1'), isFalse);
    expect(ok('dm_variant', ''), isFalse);
    expect(ok('dm_variant', 2), isFalse);
    expect(ok('dm_variant', null), isFalse);
    expect(ok('nickname', 'v1'), isFalse);
    expect(ok('uid', 'abc'), isFalse);
    expect(ok(null, 'v1'), isFalse);
    expect(ok(1, 'v1'), isFalse);
  });

  test('Firebase 미초기화(enabled=false)면 조용히 무시(예외 없음)', () async {
    final a = AnalyticsService();
    await a.setUserProperty('dm_variant', 'v2');
    await a.setUserProperty('bad', 'x');
    expect(a.enabled, isFalse);
  });

  test('main.dart가 setUserProp 핸들러를 AnalyticsService에 연결한다', () {
    final src = File('lib/main.dart').readAsStringSync();
    expect(src, contains("handlerName: 'setUserProp'"));
    expect(src, contains('_analytics.setUserProperty(args[0], args[1])'));
  });

  test('index.html: dm_variant 동기화·상점 퍼널 이벤트 배선', () {
    final html = File('assets/www/index.html').readAsStringSync();
    expect(html, contains("callHandler('setUserProp', 'dm_variant', v)"));
    expect(html, contains("logEv('shop_open', { balance: SAVE.coins })"));
    // 코인 부족 분기 3곳(스킨·트레일/테마·소모품)
    expect(RegExp(r'logBuyFail\(').allMatches(html).length, 3 + 1 /*정의*/);
  });
}
