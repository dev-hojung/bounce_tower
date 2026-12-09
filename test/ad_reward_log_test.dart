// 보상형 광고 계측 단위 테스트 (업무 #165).
// - ad_reward_earned: show 1회당 최대 1건, placement 그대로 전달
// - 보상형 미리 로드 이벤트 placement = 'preload' (전면 로드는 game_over 유지)
//
// RewardedAd는 SDK 객체라 showRewarded 전체는 돌리지 않고, showRewarded가
// 그대로 쓰는 RewardEarnedTracker·rewardedPreloadParams를 검증한다.
// 연결부(showRewarded/_loadRewarded가 이 단위를 쓰는지)는 소스 검사로 확인한다.

import 'dart:io';

import 'package:bounce_tower/ad_policy.dart';
import 'package:bounce_tower/ads.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AdEventLog log;
  late List<(String, Map<String, Object>)> sent;

  setUp(() {
    log = AdEventLog();
    sent = [];
    log.sink = (name, params) => sent.add((name, params));
  });

  List<Map<String, Object>> rewardEvents() => [
    for (final (name, params) in sent)
      if (name == 'ad_reward_earned') params,
  ];

  group('ad_reward_earned', () {
    test('AC1 콜백 1번 → 1건, 파라미터는 format·placement 두 개뿐', () {
      final t = RewardEarnedTracker(log, 'revive');
      expect(t.earned, isFalse);
      t.onEarned();
      expect(t.earned, isTrue);
      expect(rewardEvents(), [
        {'format': 'rewarded', 'placement': 'revive'},
      ]);
    });

    test('AC2 같은 show에서 콜백이 여러 번 와도 1건', () {
      final t = RewardEarnedTracker(log, 'revive');
      t.onEarned();
      t.onEarned();
      t.onEarned();
      expect(rewardEvents().length, 1);
      expect(t.earned, isTrue);
    });

    test('AC3 show를 따로 두 번 하면 각각 1건씩 2건', () {
      final first = RewardEarnedTracker(log, 'revive');
      first.onEarned();
      first.onEarned();
      final second = RewardEarnedTracker(log, 'revive');
      second.onEarned();
      expect(rewardEvents().length, 2);
    });

    test('AC4 placement revive·coin_double이 그대로 기록된다', () {
      RewardEarnedTracker(log, 'revive').onEarned();
      RewardEarnedTracker(log, 'coin_double').onEarned();
      expect(rewardEvents().map((p) => p['placement']), [
        'revive',
        'coin_double',
      ]);
      expect(rewardEvents().every((p) => p['format'] == 'rewarded'), isTrue);
    });

    test('AC5 콜백이 없으면 0건이고 earned=false', () {
      final t = RewardEarnedTracker(log, 'revive');
      expect(t.earned, isFalse);
      expect(rewardEvents(), isEmpty);
    });
  });

  group('preload placement', () {
    test('AC7 보상형 미리 로드 파라미터는 placement=preload', () {
      expect(kRewardedPreloadPlacement, 'preload');
      expect(rewardedPreloadParams(), {
        'format': 'rewarded',
        'placement': 'preload',
      });
      final loaded = rewardedPreloadParams({'latency_ms': 120});
      expect(loaded.keys.toList(), ['format', 'placement', 'latency_ms']);
      expect(loaded['placement'], 'preload');
      final failed = rewardedPreloadParams({
        'error_code': 3,
        'error_domain': 'x',
      });
      expect(failed.keys.toList(), [
        'format',
        'placement',
        'error_code',
        'error_domain',
      ]);
    });
  });

  group('연결부 소스 검사 (lib/ads.dart)', () {
    final src = File('lib/ads.dart').readAsStringSync();

    String body(String start, String end) {
      final s = src.indexOf(start);
      final e = src.indexOf(end, s);
      expect(s, greaterThanOrEqualTo(0), reason: start);
      expect(e, greaterThan(s), reason: end);
      return src.substring(s, e);
    }

    test('AC7 _loadRewarded의 3개 이벤트가 rewardedPreloadParams를 쓴다', () {
      final b = body(
        'void _loadRewarded()',
        'bool isRewardedReady()',
      ).replaceAll(RegExp(r'\s+'), ''); // 포맷(줄바꿈)과 무관하게 비교
      expect(b.contains("'game_over'"), isFalse);
      for (final ev in ['ad_request', 'ad_loaded', 'ad_load_failed']) {
        expect(
          b.contains("log.log('$ev',rewardedPreloadParams("),
          isTrue,
          reason: ev,
        );
      }
    });

    test('AC8 전면 광고 로드 이벤트는 game_over 그대로', () {
      final b = body(
        'void _loadInterstitial()',
        'Future<Map<String, Object>> maybeShowInterstitial', // #272 반환형 변경
      );
      expect("'placement': 'game_over'".allMatches(b).length, 3);
    });

    test('AC4·F1 showRewarded 기본 placement=revive, show마다 tracker 생성·사용', () {
      final b = body('Future<dynamic> showRewarded', 'void dispose()');
      expect(b.contains("{String placement = 'revive'}"), isTrue);
      expect(b.contains('RewardEarnedTracker(log, placement)'), isTrue);
      expect(b.contains('reward.onEarned()'), isTrue);
      expect(b.contains('finish(a, reward.earned)'), isTrue);
      expect(b.contains("finish(a, 'noad')"), isTrue);
    });
  });
}
