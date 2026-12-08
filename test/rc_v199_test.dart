// #199 (#161 A + #162 §6) Remote Config 신규 키 6개 — Dart 클램프·기본값·웹 전달(toJson)·웹 이중 클램프 배선.
// 웹 동작(폭별 회전량·시간 가드·미션 v2·보너스)은 tool/webtest/v199_flow.mjs가 헤드리스 Chrome으로 검증한다.
import 'dart:io';

import 'package:bounce_tower/remote_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  dynamic c(String k, dynamic v) => RemoteConfigService.clampForTest(k, v);

  test('기본값: 타입·값 (double은 소수 리터럴, int는 int)', () {
    expect(RemoteConfigService.defaultForTest('rotate_per_screen'), isA<double>());
    expect(RemoteConfigService.defaultForTest('rotate_per_screen'), 3.12);
    expect(RemoteConfigService.defaultForTest('dm_v2_enabled'), false);
    expect(RemoteConfigService.defaultForTest('dm_reward_mult'), isA<double>());
    expect(RemoteConfigService.defaultForTest('dm_bonus_coins'), isA<int>());
    expect(RemoteConfigService.defaultForTest('dm_bonus_coins'), 30);
    expect(RemoteConfigService.defaultForTest('dm_ad_bonus_enabled'), true);
    expect(RemoteConfigService.defaultForTest('dm_ad_bonus_mult'), isA<double>());
  });

  test('rotate_per_screen: 10 → 5.0, 0.5 → 2.0, 범위 안 그대로', () {
    expect(c('rotate_per_screen', 10.0), 5.0);
    expect(c('rotate_per_screen', 0.5), 2.0);
    expect(c('rotate_per_screen', 3.5), 3.5);
  });

  test('dm_* 클램프: 배율 0.75~1.25, 보너스 0~50(int), 광고 배율 0~1', () {
    expect(c('dm_reward_mult', 2.0), 1.25);
    expect(c('dm_reward_mult', 0.1), 0.75);
    expect(c('dm_bonus_coins', 99), 50);
    expect(c('dm_bonus_coins', -5), 0);
    expect(c('dm_bonus_coins', 30.6), 31);
    expect(c('dm_ad_bonus_mult', 5.0), 1.0);
    expect(c('dm_ad_bonus_mult', -1.0), 0.0);
  });

  test('init() 전(=Firebase 실패·오프라인) toJson: 새 키 6개가 기본값으로 웹에 간다', () {
    final j = RemoteConfigService().toJson();
    expect(j['rotatePerScreen'], 3.12);
    expect(j['dmV2'], false);
    expect(j['dmRewardMult'], 1.0);
    expect(j['dmBonus'], 30);
    expect(j['dmAdBonus'], true);
    expect(j['dmAdMult'], 1.0);
  });

  test('index.html: 웹 이중 클램프 범위가 Dart _bounds와 같고, bool은 === true로만 켠다', () {
    final html = File('assets/www/index.html').readAsStringSync();
    expect(html, contains('rotatePerScreen: [2.0, 5.0, 3.12]'));
    expect(html, contains('dmRewardMult: [0.75, 1.25, 1.0]'));
    expect(html, contains('dmBonus: [0, 50, 30, true]'));
    expect(html, contains('dmAdMult: [0.0, 1.0, 1.0]'));
    expect(html, contains('RC.dmV2 = c.dmV2 === true;'));
    // 감도: 회전 공식이 폭 정규화식을 쓴다(px당 고정 회전량 제거)
    expect(html, isNot(contains('rotateSpeed')));
    expect(html, contains('tower.rotation.y += rotationFor(dx)'));
    // 광고 보너스는 보상형 daily_bonus placement로만 요청
    expect(html, contains("}, 'daily_bonus');"));
  });
}
