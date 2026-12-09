// #272 전면 광고 노출 결과 반환 + 웹 판수 카운터(runsSinceAd) 리셋 조건.
// ① Dart: maybeShowInterstitial이 경로마다 {shown, reason}을 돌려준다.
//    건너뜀 경로는 canRequestAds=false·광고 미로드라 SDK를 부르지 않으므로 직접 실행한다.
//    표시 실패·닫힘 경로는 SDK 객체가 필요해 소스 문자열로 연결을 고정한다.
// ② 웹: showInterstitialThen 블록 배선(문자열) + node 시나리오 S1~S7.
//    node가 없으면 동작 검사만 건너뛰고 배선 검사는 항상 돈다.
import 'dart:convert';
import 'dart:io';

import 'package:bounce_tower/ad_policy.dart';
import 'package:bounce_tower/ads.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('maybeShowInterstitial 반환값 (Dart, AC1)', () {
    late AdEventLog log;
    late List<(String, Map<String, Object>)> sent;
    late AdManager ads;
    late DateTime now;

    setUp(() {
      log = AdEventLog();
      sent = [];
      log.sink = (name, params) => sent.add((name, params));
      ads = AdManager(log: log); // canRequestAds=false → SDK 로드 호출 없음
      now = DateTime(2026, 12, 9, 12);
    });

    List<Map<String, Object>> skipped() => [
      for (final (n, p) in sent)
        if (n == 'ad_skipped') p,
    ];

    Future<AdPolicy> policyWith({
      int coldStarts = 2,
      bool closedNow = false,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final p = AdPolicy(prefs, clock: () => now);
      for (var i = 0; i < coldStarts; i++) {
        await p.onColdStart();
      }
      if (closedNow) await p.recordFullscreenClosed();
      return p;
    }

    test('adFree → {shown:false, reason:ad_free} + ad_skipped 1건', () async {
      ads.adFree = true;
      ads.policy = await policyWith();
      expect(await ads.maybeShowInterstitial(), {
        'shown': false,
        'reason': 'ad_free',
      });
      expect(skipped(), [
        {
          'format': 'interstitial',
          'placement': 'game_over',
          'reason': 'ad_free',
        },
      ]);
    });

    test('policy 없음 → first_session', () async {
      expect(await ads.maybeShowInterstitial(), {
        'shown': false,
        'reason': 'first_session',
      });
      expect(skipped().single['reason'], 'first_session');
    });

    test('정책상 첫 세션 → first_session', () async {
      ads.policy = await policyWith(coldStarts: 1);
      expect(await ads.maybeShowInterstitial(), {
        'shown': false,
        'reason': 'first_session',
      });
    });

    test('쿨다운 → cooldown', () async {
      ads.policy = await policyWith(closedNow: true);
      expect(await ads.maybeShowInterstitial(), {
        'shown': false,
        'reason': 'cooldown',
      });
      expect(skipped().single['reason'], 'cooldown');
    });

    test('미로드 → not_loaded', () async {
      ads.policy = await policyWith();
      expect(await ads.maybeShowInterstitial(placement: 'home'), {
        'shown': false,
        'reason': 'not_loaded',
      });
      expect(skipped(), [
        {'format': 'interstitial', 'placement': 'home', 'reason': 'not_loaded'},
      ]);
    });

    test('interstitialResult 형태', () {
      expect(interstitialResult(shown: true), {'shown': true});
      expect(interstitialResult(shown: false, reason: kSkipShowFailed), {
        'shown': false,
        'reason': 'show_failed',
      });
      // ad_policy.dart enum은 넓히지 않았다(Strike Log와 동일 유지)
      expect(AdSkipReason.values.map((e) => e.code), [
        'first_session',
        'cooldown',
        'not_loaded',
      ]);
    });

    test('닫힘 → shown:true, 표시 실패 → show_failed (소스 연결)', () {
      final src = File('lib/ads.dart').readAsStringSync();
      final i = src.indexOf(
        'Future<Map<String, Object>> maybeShowInterstitial',
      );
      final b = src
          .substring(i, src.indexOf('// ─', i))
          .replaceAll(RegExp(r'\s+'), '');
      expect(b.contains('Completer<Map<String,Object>>()'), isTrue);
      expect(
        b.contains(
          'p!.recordFullscreenClosed();finish(a,interstitialResult(shown:true));',
        ),
        isTrue,
      );
      expect(
        b.contains(
          'finish(a,interstitialResult(shown:false,reason:kSkipShowFailed));',
        ),
        isTrue,
      );
      expect(b.contains('completer.complete(result)'), isTrue);
    });
  });

  group('showInterstitialThen 배선 (웹 문자열, AC2·AC4)', () {
    final html = File('assets/www/index.html').readAsStringSync();
    final s = html.indexOf('function showInterstitialThen(cb) {');
    final block = html.substring(s, html.indexOf('\n}\n', s) + 2);

    test('네이티브 응답 전 선제 리셋이 없다', () {
      expect(s, greaterThanOrEqualTo(0));
      final beforeCall = block.substring(0, block.indexOf('const onRes'));
      expect(beforeCall.contains('runsSinceAd'), isFalse);
      expect('runsSinceAd = 0'.allMatches(block).length, 1);
    });

    test('shown === true 일 때만 리셋, 15초 안전장치 유지', () {
      expect(block.contains('res && res.shown === true'), isTrue);
      expect(block.contains('setTimeout(go, 15000)'), isTrue);
      expect(
        block.contains('if (!shouldShowInterstitial()) { cb(); return; }'),
        isTrue,
      );
    });

    test('판수 게이트·증가 위치는 그대로', () {
      expect(
        html.contains(
          'return (SAVE.runsSinceAd || 0) >= RC.interstitialEveryRuns;',
        ),
        isTrue,
      );
      expect(
        html.contains(
          'if ((SAVE.stats.games || 0) <= RC.firstRunsNoAds) return false;',
        ),
        isTrue,
      );
      expect(
        html.contains('SAVE.runsSinceAd = (SAVE.runsSinceAd || 0) + 1;'),
        isTrue,
      );
    });
  });

  group('showInterstitialThen 동작 (node, S1~S7)', () {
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
      final html = File('assets/www/index.html').readAsStringSync();
      final s = html.indexOf('function showInterstitialThen(cb) {');
      final block = html.substring(s, html.indexOf('\n}\n', s) + 2);
      final dir = Directory.systemTemp.createTempSync('bt_interstitial_');
      final f = File('${dir.path}/interstitial.js')
        ..writeAsStringSync('$_prelude\n$block\n$_scenarios');
      final p = Process.runSync('node', [f.path]);
      dir.deleteSync(recursive: true);
      expect(p.exitCode, 0, reason: '${p.stderr}');
      r = jsonDecode((p.stdout as String).trim()) as Map<String, dynamic>;
    });

    test('S1 건너뜀(cooldown) → 카운터 유지, 다음 Retry에서 다시 호출', () {
      expect(r['S1'], {'after': 3, 'cb': 1, 'calls': 2, 'inFlight': false});
    }, skip: skip);

    test('S2 노출 → 0으로 리셋, 이후 M-1판은 호출 없음, M판째 호출', () {
      expect(r['S2'], {
        'after': 0,
        'cb': 1,
        'callsAfter': [1, 1, 2],
      });
    }, skip: skip);

    test('S3 타임아웃 → 늦은 shown:true: 카운터 0, cb 1회', () {
      expect(r['S3'], {'atTimeout': 3, 'after': 0, 'cb': 1, 'inFlight': false});
    }, skip: skip);

    test('S4 reject → 카운터 유지, cb 1회', () {
      expect(r['S4'], {'after': 3, 'cb': 1, 'inFlight': false});
    }, skip: skip);

    test('S5 null·undefined·"true"·1·{}·show_failed 응답 → 카운터 유지', () {
      expect(r['S5'], {
        'after': [3, 3, 3, 3, 3, 3],
        'cb': [1, 1, 1, 1, 1, 1],
      });
    }, skip: skip);

    test('S6 응답 → 타임아웃 순서에서도 cb 1회', () {
      expect(r['S6'], {'after': 0, 'cb': 1});
    }, skip: skip);

    test('S7 네이티브 호출이 동기 예외 → 카운터 유지, cb 1회', () {
      expect(r['S7'], {'after': 3, 'cb': 1, 'inFlight': false});
    }, skip: skip);
  });
}

// 테스트 대역: 수동 타이머, 저장, 판수 게이트(M=3), 네이티브 응답 제어.
const _prelude = r'''
var SAVE = { runsSinceAd: 0 };
var saves = 0;
function save() { saves++; }
var M = 3;
function shouldShowInterstitial() { return (SAVE.runsSinceAd || 0) >= M; }
var adInFlight = false;
var timers = [];
function setTimeout(f) { timers.push(f); }
var calls = 0;
var nextNative = null; // () => Promise
var window = { showInterstitialNative: function () { calls++; return nextNative(); } };
''';

const _scenarios = r'''
function deferred() { let res, rej; const p = new Promise((a, b) => { res = a; rej = b; }); return { p, res, rej }; }
const flush = () => new Promise((r) => setImmediate(r));
function reset(n) { SAVE.runsSinceAd = n; calls = 0; timers = []; adInFlight = false; }
(async () => {
  const out = {};
  // S1
  reset(3); let cb = 0;
  nextNative = () => Promise.resolve({ shown: false, reason: 'cooldown' });
  showInterstitialThen(() => cb++); await flush();
  const s1after = SAVE.runsSinceAd;
  SAVE.runsSinceAd += 1; // 다음 판 종료
  showInterstitialThen(() => {}); await flush();
  out.S1 = { after: s1after, cb, calls, inFlight: adInFlight };
  // S2
  reset(3); cb = 0;
  nextNative = () => Promise.resolve({ shown: true });
  showInterstitialThen(() => cb++); await flush();
  const s2after = SAVE.runsSinceAd; const callsAfter = [];
  for (let i = 0; i < 3; i++) { SAVE.runsSinceAd += 1; showInterstitialThen(() => {}); await flush(); callsAfter.push(calls); }
  out.S2 = { after: s2after, cb, callsAfter };
  // S3
  reset(3); cb = 0; let d = deferred(); nextNative = () => d.p;
  showInterstitialThen(() => cb++); timers.forEach((f) => f());
  const atTimeout = SAVE.runsSinceAd;
  d.res({ shown: true }); await flush();
  out.S3 = { atTimeout, after: SAVE.runsSinceAd, cb, inFlight: adInFlight };
  // S4
  reset(3); cb = 0; nextNative = () => Promise.reject(new Error('x'));
  showInterstitialThen(() => cb++); await flush(); timers.forEach((f) => f());
  out.S4 = { after: SAVE.runsSinceAd, cb, inFlight: adInFlight };
  // S5
  const after = [], cbs = [];
  for (const v of [null, undefined, { shown: 'true' }, { shown: 1 }, {}, { shown: false, reason: 'show_failed' }]) {
    reset(3); cb = 0; nextNative = () => Promise.resolve(v);
    showInterstitialThen(() => cb++); await flush(); timers.forEach((f) => f());
    after.push(SAVE.runsSinceAd); cbs.push(cb);
  }
  out.S5 = { after, cb: cbs };
  // S6
  reset(3); cb = 0; nextNative = () => Promise.resolve({ shown: true });
  showInterstitialThen(() => cb++); await flush(); timers.forEach((f) => f());
  out.S6 = { after: SAVE.runsSinceAd, cb };
  // S7
  reset(3); cb = 0; nextNative = () => { throw new Error('no bridge'); };
  showInterstitialThen(() => cb++); await flush(); timers.forEach((f) => f());
  out.S7 = { after: SAVE.runsSinceAd, cb, inFlight: adInFlight };
  console.log(JSON.stringify(out));
})();
''';
