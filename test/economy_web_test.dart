// #154 코인·스킨 경제 보정 검사.
// ① Dart Remote Config의 coin_mult 안전 범위(0.75~1.25)
// ② 웹(index.html) MASTER 수집품 3종·이중 clamp·구매 즉시 저장·경제 이벤트 배선
// 웹 로직은 문자열로 고정해 회귀로 빠지지 않게 한다(동작 검증은 개발 보고서의 node 실행 결과).
import 'dart:io';

import 'package:bounce_tower/remote_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('coin_mult clamp (Dart)', () {
    double c(num v) =>
        RemoteConfigService.clampForTest('coin_mult', v.toDouble()) as double;

    test('범위 밖 값은 끝값으로, 범위 안은 그대로', () {
      expect(c(10), 1.25);
      expect(c(0.1), 0.75);
      expect(c(1.1), closeTo(1.1, 1e-9));
      expect(c(0.75), 0.75);
      expect(c(1.25), 1.25);
    });

    test('원격 값이 없거나 초기화 실패 시 기본값 1.0', () {
      expect(RemoteConfigService.defaultForTest('coin_mult'), 1.0);
      // init()을 부르지 않은(=Firebase 실패와 같은) 상태의 웹 전달값
      expect(RemoteConfigService().toJson()['coinMult'], 1.0);
    });

    test('숫자가 아니면 clamp하지 않고 그대로 둔다(기존 _coerce가 타입을 보장)', () {
      expect(RemoteConfigService.clampForTest('coin_mult', 'x'), 'x');
    });
  });

  group('index.html 경제 배선', () {
    final html = File('assets/www/index.html').readAsStringSync();

    String block(String start, String end) {
      final i = html.indexOf(start);
      expect(i, greaterThanOrEqualTo(0), reason: '$start 없음');
      return html.substring(i, html.indexOf(end, i));
    }

    test('MASTER 3종이 각 배열의 맨 끝에, 정해진 가격으로 있다', () {
      final skins = block('const SKINS = [', '];');
      final trails = block('const TRAILS = [', '];');
      final themes = block('const THEMES = [', '];');
      expect(skins, contains("id: 'm_solar'"));
      expect(skins, contains('price: 1000'));
      expect(trails, contains("id: 'm_comet'"));
      expect(trails, contains('price: 1200'));
      expect(themes, contains("id: 'm_eclipse'"));
      expect(themes, contains('price: 1500'));
      // 맨 끝: MASTER 뒤에 다른 id가 없어야 한다
      for (final pair in [
        [skins, 'm_solar'],
        [trails, 'm_comet'],
        [themes, 'm_eclipse'],
      ]) {
        final tail = pair[0].substring(pair[0].indexOf(pair[1]));
        expect("id: '".allMatches(tail).length, 0,
            reason: '${pair[1]} 뒤에 항목이 있음');
      }
    });

    test('기존 수집품 가격은 바뀌지 않았다(합계 2,700 — 공 1360·꼬리 630·배경 710)', () {
      final all = block('const SKINS = [', '];') +
          block('const TRAILS = [', '];') +
          block('const THEMES = [', '];');
      final prices = RegExp(r"id: '(\w+)'[^\n]*?price: (\d+)")
          .allMatches(all)
          .where((m) => !m[1]!.startsWith('m_'))
          .map((m) => int.parse(m[2]!));
      expect(prices.fold<int>(0, (a, b) => a + b), 2700);
    });

    test('MASTER 효과 주기는 광과민성 기준(공 1초·배경 8초 이상)을 지킨다', () {
      final m = RegExp(
              r'MASTER_PULSE_MS = (\d+), MASTER_COMET_MS = (\d+), MASTER_SHIFT_MS = (\d+)')
          .firstMatch(html)!;
      expect(int.parse(m[1]!), greaterThanOrEqualTo(1000));
      expect(int.parse(m[2]!), greaterThanOrEqualTo(1000));
      expect(int.parse(m[3]!), greaterThanOrEqualTo(8000));
    });

    test('RAGE 분기가 MASTER pulse보다 먼저 온다', () {
      final rage = html.indexOf('if (rageLeft > 0) point.intensity');
      final pulse = html.indexOf('else if (currentSkin().pulse)');
      expect(rage, greaterThan(0));
      expect(pulse, greaterThan(rage));
    });

    test('웹 쪽 coin_mult 이중 clamp(Dart와 같은 범위)', () {
      expect(html, contains('const COIN_MULT_MIN = 0.75, COIN_MULT_MAX = 1.25;'));
      expect(html, contains('RC.coinMult = clampCoinMult(c.coinMult);'));
      final f = block('function clampCoinMult(v)', '\n}');
      expect(f, contains("typeof v !== 'number' || !isFinite(v)) return 1.0"));
    });

    // #155: 원장 구조로 바뀌어 구매 즉시 백업(#154 cloudPushNow)은 필요 없어 제거 → 구매도 디바운스 1회
    test('구매 3경로는 save()만(즉시 백업 없음) + shop_buy 확장 파라미터', () {
      for (final fn in [
        'function onSkinTap(',
        'function onBuyEquip(',
        'function onBuyItem(',
      ]) {
        final body = block(fn, '\nfunction ');
        expect(body, contains('save();'), reason: fn);
        expect(body, contains('balance_after: SAVE.coins'), reason: fn);
        expect(body, contains('tier: shopTierOf('), reason: fn);
      }
      expect(html, isNot(contains('cloudPushNow')));
    });

    test('commitRun은 지급 직후 run_coins를 1회 남긴다', () {
      final body = block('function commitRun()', 'function revive()');
      expect('run_coins'.allMatches(body).length, 1);
      expect(body, contains('addCoins(earned);'));
      expect(body.indexOf('addCoins(earned);'),
          lessThan(body.indexOf("logEv('run_coins'")));
      expect(body, contains('earned: earned'));
      expect(body, contains('balance: SAVE.coins'));
    });

    // #157: 소모품은 max 병합이 아니라 원장 병합. 가격·효과·출석 소모품 보상은 바뀌지 않는다.
    test('#157 소모품: mergeCloud에 max 병합 없음, 가격·출석 보상 불변', () {
      final m = block('function mergeCloud(', '\n}');
      expect(m, contains('itemLedgerMerge(SAVE, c);'));
      expect(m, isNot(contains('_maxNum(SAVE.items')));
      expect(m, isNot(contains('_maxNum(SAVE.boosterRuns')));
      expect(m, isNot(contains('_maxNum(c.items')));
      final cons = block('const CONSUMABLES = [', '];');
      expect(cons, contains("id: 'revive',  name: L('Revive Ticket', '부활권'),     price: 80,"));
      expect(cons, contains("id: 'booster', name: L('Coin Booster', '코인 부스터'), price: 120,"));
      expect(cons, contains("id: 'shield',  name: L('Start Shield', '시작 보호막'), price: 60,"));
      final daily = block('const DAILY_REWARDS = [', '];');
      expect(RegExp(r'\{ item: ').allMatches(daily).length, 2);
      final lines = daily.split('\n').where((l) => l.trim().startsWith('{')).toList();
      expect(lines[3], contains("{ item: 'booster' }"));
      expect(lines[5], contains("{ item: 'shield' }"));
      expect(html, contains('const BOOSTER_PACK_RUNS = 3;'));
    });

    test('저장 키·보유 병합은 그대로, 코인은 원장 병합(bt_save_v2, _unionArr, ledgerMerge)', () {
      expect(html, contains("const SAVE_KEY = 'bt_save_v2';"));
      expect(html,
          contains('SAVE.ownedSkins = _unionArr(SAVE.ownedSkins, c.ownedSkins);'));
      // QA #154 높음: 잔액 max 병합(코인 복구 원인)을 원장 병합으로 교체
      expect(html, isNot(contains('SAVE.coins = _maxNum(SAVE.coins, c.coins);')));
      expect(html, contains('ledgerMerge(SAVE, c);'));
    });
  });
}
