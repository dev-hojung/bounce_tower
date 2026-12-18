import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad_policy.dart';
import 'ads.dart';
import 'analytics.dart';
import 'firebase_options.dart';
import 'notifications.dart';
import 'ranking.dart';
import 'remote_config.dart';

/// 로컬 자산(assets/www)을 서빙할 내장 HTTP 서버. 상대경로(vendor/*.js)가
/// 그대로 동작하도록 localhost로 서빙한다.
final InAppLocalhostServer _localhostServer =
    InAppLocalhostServer(documentRoot: 'assets/www', port: 8080);

/// 게임 페이지 URL. debug 빌드에서만 `?dev=1`을 붙여 개발용 튜닝 패널을 연다.
/// profile·release 빌드(출시 후보·홍보 녹화용)에서는 패널이 아예 표시되지 않는다.
String gameUrl({required bool debug}) =>
    'http://localhost:8080/index.html${debug ? '?dev=1' : ''}';

/// 앱 안 정책 링크 허용 목록(#454). 계정 창의 "Privacy policy · Terms of use"가
/// `callHandler('openPolicy', kind, lang)`로 연다. 기준 문서는 app-policies 저장소
/// (`bounce-tower/privacy/`, `bounce-tower/terms/`)이고, 슬러그는
/// app-policies `tools/check_policies.py`가 이 파일과 대조한다.
const Map<String, String> policyUrls = {
  'privacy': 'https://dev-hojung.github.io/app-policies/bounce-tower/privacy/',
  'terms': 'https://dev-hojung.github.io/app-policies/bounce-tower/terms/',
};

/// JS가 보낸 [kind]·[lang]을 열 URL로 바꾼다. 허용 목록([policyUrls]) 밖의 값이면
/// null — 웹 쪽이 임의 URL을 시스템 브라우저로 열 수 없게 한다.
/// 한국어(`ko`)면 한국어 섹션(`#ko`)으로 연다.
Uri? policyUriFor(Object? kind, [Object? lang]) {
  final base = policyUrls[kind];
  if (base == null) return null;
  return Uri.parse(lang == 'ko' ? '$base#ko' : base);
}

/// 게임 WebView 설정.
///
/// `disableVerticalScroll`/`disableHorizontalScroll`은 **켜면 안 된다.**
/// flutter_inappwebview_android는 둘 다 true이면 OnTouchListener에서
/// ACTION_MOVE를 모두 소비해 웹에 pointermove/touchmove가 가지 않는다
/// (InAppWebView.java `onTouch`). 그러면 드래그로 타워가 돌지 않고 상점 목록도
/// 스크롤되지 않는다(#56). 페이지 스크롤은 index.html의 `overflow:hidden`과
/// `touch-action:none`으로 이미 막혀 있다.
InAppWebViewSettings gameWebViewSettings() => InAppWebViewSettings(
      transparentBackground: true,
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      disableContextMenu: true,
      supportZoom: false,
      // Android localhost(http) 허용
      mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
    );

/// 안전영역(노치·펀치홀·제스처 바)을 웹 CSS 변수 `--safe-*`로 넣는 JS(#474).
///
/// Android WebView에서는 `env(safe-area-inset-*)`가 0으로 나올 수 있어서
/// Flutter가 계산한 값을 직접 넣는다. Android 15(targetSdk 35+)는 엣지 투 엣지가
/// 강제라 이 값이 HUD·모달이 가려지지 않게 하는 유일한 근거다.
String safeAreaJs(EdgeInsets p) => "var d=document.documentElement.style;"
    "d.setProperty('--safe-top','${p.top}px');"
    "d.setProperty('--safe-bottom','${p.bottom}px');"
    "d.setProperty('--safe-left','${p.left}px');"
    "d.setProperty('--safe-right','${p.right}px');";

/// 브랜드 배경색(#81). 스플래시(pubspec `flutter_native_splash`), Android NormalTheme
/// (`res/values/colors.xml` brand_bg), 웹 `html, body`와 반드시 같은 값.
const Color kBrandBg = Color(0xFF1A0E33);

/// 지표·크래시 수집. main()에서 Firebase 초기화 직후 켜고, 이후 브리지가 쓴다.
final AnalyticsService _analytics = AnalyticsService();

/// 광고 정책 게이트. SharedPreferences 실패 시 null → 전면 광고를 띄우지 않는다.
AdPolicy? _adPolicy;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 세로 고정 + 풀스크린(상태바/내비바 숨김) — 게임 몰입감
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  await MobileAds.instance.initialize();

  // 광고 정책 게이트: 세션 수 집계(첫 세션에는 전면 광고 없음).
  try {
    final prefs = await SharedPreferences.getInstance();
    _adPolicy = AdPolicy(prefs);
    await _adPolicy!.onColdStart();
  } catch (e) {
    debugPrint('AdPolicy 초기화 실패(전면 광고 비활성): $e');
  }

  // Firebase는 **여기서 한 번만** 초기화한다(RankingService는 이걸 재사용).
  // 크래시 핸들러를 runApp 이전에 걸어야 초기 프레임 예외까지 잡힌다.
  // 미설정·오프라인이면 그대로 목업 모드로 계속 간다.
  try {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
    await _analytics.init();
  } catch (e) {
    debugPrint('Firebase 초기화 실패(목업 모드로 계속): $e');
  }

  // 포트가 이미 점유된 경우(이전 인스턴스 잔존 등) 예외로 앱이 아예 못 뜨는 걸 막는다.
  // 서버가 이미 떠 있으면 WebView 로드는 그대로 성공하므로 계속 진행한다.
  try {
    await _localhostServer.start();
  } catch (e) {
    debugPrint('로컬 서버 시작 실패(이미 실행 중일 수 있음): $e');
  }

  runApp(const BounceTowerApp());
}

class BounceTowerApp extends StatelessWidget {
  const BounceTowerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Bounce Tower',
      debugShowCheckedModeBanner: false,
      home: GameScreen(),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  final AdManager _ads = AdManager();
  final RankingService _ranking = RankingService();
  final RemoteConfigService _config = RemoteConfigService();
  InAppWebViewController? _web;

  /// 페이지 로드가 끝나 `--safe-*`를 넣을 수 있는 상태인지.
  bool _pageReady = false;

  /// 마지막으로 웹에 넣은 안전영역. 같은 값이면 다시 넣지 않는다.
  EdgeInsets? _injectedSafeArea;

  /// 현재 안전영역을 웹에 넣는다(#474). onLoadStop 한 번만이 아니라 인셋이 바뀔 때마다
  /// (180° 회전으로 컷아웃이 아래로 감·멀티윈도우·폴더블 접힘·펼침 등) 다시 넣는다.
  /// 몰입 모드에서 시스템 바를 잠깐 띄우는 것은 인셋을 바꾸지 않는다(API 33 에뮬레이터 확인).
  /// [force]는 새 페이지 로드 직후처럼 웹 쪽 값이 초기화된 경우에 쓴다.
  Future<void> _injectSafeArea({bool force = false}) async {
    final web = _web;
    if (!mounted || web == null || !_pageReady) return;
    final p = MediaQuery.paddingOf(context);
    if (!force && p == _injectedSafeArea) return;
    _injectedSafeArea = p;
    if (kDebugMode) debugPrint('[safe-area] inject $p');
    try {
      await web.evaluateJavascript(source: safeAreaJs(p));
    } catch (_) {/* WebView가 정리되는 중이면 무시 */}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery.paddingOf에 의존을 걸어 둔다 → 안전영역이 바뀌면 여기가 다시 불린다.
    MediaQuery.paddingOf(context);
    _injectSafeArea();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _adPolicy?.onBackground();
    } else if (state == AppLifecycleState.resumed) {
      _adPolicy?.onForeground();
    }
  }

  /// 광고가 화면을 덮는 동안 웹 게임 루프·사운드를 멈추고, 닫히면 다시 켠다.
  void _webCall(String fn) {
    _web?.evaluateJavascript(source: 'window.$fn && window.$fn();');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ads.policy = _adPolicy;
    _ads.log.sink = (name, params) => _analytics.logEvent(name, params);
    _ads.onFullscreenShow = () => _webCall('btAdPause');
    _ads.onFullscreenHide = () => _webCall('btAdResume');
    // ATT(iOS): 앱이 활성화된 뒤 추적 동의를 요청하고, 그 다음 광고를 프리로드.
    WidgetsBinding.instance.addPostFrameCallback((_) => _initTrackingThenAds());
  }

  Future<void> _initTrackingThenAds() async {
    try {
      final status =
          await AppTrackingTransparency.trackingAuthorizationStatus;
      if (status == TrackingStatus.notDetermined) {
        // 시스템 권한창이 앱 표시 직후 바로 뜨지 않도록 약간 지연
        await Future.delayed(const Duration(milliseconds: 600));
        await AppTrackingTransparency.requestTrackingAuthorization();
      }
    } catch (_) {
      // Android 등 ATT 미지원 플랫폼은 무시
    }
    // UMP 동의(EEA·영국) — 동의 절차가 끝난 뒤에만 광고를 요청한다.
    try {
      await _ads.gatherConsent();
    } catch (_) {}
    _ads.preloadAll();

    // 리텐션 로컬 알림 (출석/복귀)
    try {
      await NotificationService.init();
      await NotificationService.scheduleReminders();
      await NotificationService.debugDumpPending('start');
    } catch (_) {/* 알림 실패는 게임 동작에 영향 없음 */}

    // 계정(익명) + 랭킹 (Firebase 미설정이면 자동 비활성 → 목업 랭킹 유지)
    try {
      await _ranking.init();
    } catch (_) {}

    // Remote Config — Firebase 초기화(ranking.init) 이후에만 유효.
    // 실패해도 기본값이 남으므로 게임 동작에는 영향 없음.
    try {
      await _config.init();
      // 180초 미만 값은 AdPolicy가 무시한다(AC-B3).
      _adPolicy?.cooldown = _config.interstitialGap;
    } catch (_) {}
  }

  /// JS에서 넘어온 인자 중 [i]번째를 int로. 없거나 숫자가 아니면 0.
  static int _argInt(List<dynamic> args, int i) {
    if (i >= args.length) return 0;
    final v = args[i];
    return v is num ? v.toInt() : 0;
  }

  /// 랭킹 조회 두 번째 인자 `{ more, force, name }`. 없으면 전부 기본값(하위 호환).
  static ({bool more, bool force, String? name}) _rankOpts(
      List<dynamic> args) {
    final o = (args.length > 1 && args[1] is Map) ? args[1] as Map : const {};
    final name = o['name'];
    return (
      more: o['more'] == true,
      force: o['force'] == true,
      name: name is String && name.isNotEmpty ? name : null,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ads.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 스플래시·NormalTheme·웹 body와 같은 브랜드 배경색 → 로딩 중 색이 튀지 않는다(#81)
    return Scaffold(
      backgroundColor: kBrandBg,
      body: SafeArea(
        top: false,
        bottom: false,
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(gameUrl(debug: kDebugMode))),
          initialSettings: gameWebViewSettings(),
          onWebViewCreated: (controller) {
            // ── JS → Dart 브리지 핸들러 등록 (index.html 브리지 스크립트와 짝) ──
            // 규격: docs/bridge.md
            _web = controller;

            // 보상형 광고: true(보상완료) | false(중도종료·중복호출) | 'noad'(광고없음, 보상 없음)
            // callHandler('showRewarded', placement)
            controller.addJavaScriptHandler(
              handlerName: 'showRewarded',
              callback: (args) => _ads.showRewarded(
                  placement: args.isNotEmpty ? '${args[0]}' : 'revive'),
            );

            // 보상형 버튼 노출 여부 — 로드된 광고가 없으면 버튼을 숨긴다(AC-B7).
            controller.addJavaScriptHandler(
              handlerName: 'isRewardedReady',
              callback: (args) => _ads.isRewardedReady(),
            );

            // UMP: 설정의 "광고 동의 다시 설정" 노출 여부 / 실행 (AC-B16)
            controller.addJavaScriptHandler(
              handlerName: 'privacyOptionsRequired',
              callback: (args) => _ads.privacyOptionsRequired(),
            );
            controller.addJavaScriptHandler(
              handlerName: 'showPrivacyOptions',
              callback: (args) async {
                await _ads.showPrivacyOptions();
                return null;
              },
            );

            // 전면 광고: 게임 종료 후 다시하기/홈 전환 시.
            // **광고가 닫힌 뒤에** Promise가 resolve된다 — 웹은 이걸 기다렸다가
            // 다음 판을 시작한다(광고가 진행 중인 판을 덮는 문제 방지).
            controller.addJavaScriptHandler(
              handlerName: 'showInterstitial',
              callback: (args) => _ads.maybeShowInterstitial(),
            );

            // 광고 제거(IAP) 상태 반영
            controller.addJavaScriptHandler(
              handlerName: 'setAdFree',
              callback: (args) {
                _ads.adFree = true;
                return null;
              },
            );

            // 랭킹: 최고 점수 제출 → 모든 쓰기 성공 여부(bool)
            // callHandler('submitScore', best, name, seasonBest)
            // 웹은 최고점(전체·시즌)이 오른 판에서만 부른다(#153 쓰기 축소).
            controller.addJavaScriptHandler(
              handlerName: 'submitScore',
              callback: (args) {
                final name = args.length > 1 ? '${args[1]}' : 'Player';
                return _ranking.submitScore(_argInt(args, 0), name,
                    seasonBest: _argInt(args, 2));
              },
            );

            // 랭킹: 상위 20(더 보기 50) + 내 순위 — 로컬 캐시(#153)
            // callHandler('getLeaderboard', myBest, { more, force, name })
            // 응답 { top, myRank, myBest, fetchedAt, stale, count, canMore, error }
            // Firebase 미설정이면 null 반환 → 웹은 목업 랭킹 사용
            controller.addJavaScriptHandler(
              handlerName: 'getLeaderboard',
              callback: (args) {
                final o = _rankOpts(args);
                return _ranking.getLeaderboard(_argInt(args, 0),
                    more: o.more, force: o.force, name: o.name);
              },
            );

            // 시즌 랭킹 — callHandler('getSeasonLeaderboard', mySeasonBest, opts)
            // 전체 랭킹 형태 + { seasonId, seasonIndex, endsAt }
            controller.addJavaScriptHandler(
              handlerName: 'getSeasonLeaderboard',
              callback: (args) {
                final o = _rankOpts(args);
                return _ranking.getSeasonLeaderboard(_argInt(args, 0),
                    more: o.more, force: o.force, name: o.name);
              },
            );

            // 알림 권한 — callHandler('requestNotificationPermission')
            // 웹이 첫 보상(출석/미션) 수령 직후에 부른다. 앱 시작 시 ATT와
            // 겹쳐 뜨지 않게 하려는 것 → B4.
            controller.addJavaScriptHandler(
              handlerName: 'requestNotificationPermission',
              callback: (args) => NotificationService.requestPermission(),
            );

            // #368 출석 동기화 — callHandler('dailyClaimed', 'YYYY-MM-DD') → bool
            // 웹이 출석 지급 직후·시작 동기화·클라우드 병합 뒤 SAVE.daily.last를 보낸다.
            // 네이티브는 저장(bt_daily_last)하고 19시 출석 알림(id 100~113)만 다시 예약 →
            // 이미 받은 날에는 19시 알림이 가지 않는다. 형식이 깨진 값은 false(변화 없음).
            controller.addJavaScriptHandler(
              handlerName: 'dailyClaimed',
              callback: (args) async {
                final ok = await NotificationService.onDailyClaimed(
                    args.isNotEmpty ? args[0] : null);
                await NotificationService.debugDumpPending('dailyClaimed');
                return ok;
              },
            );

            // 지표 — callHandler('logEvent', 'game_over', { score: 12, ... })
            // 이름·파라미터 검증은 AnalyticsService가 담당(잘못된 건 조용히 무시).
            controller.addJavaScriptHandler(
              handlerName: 'logEvent',
              callback: (args) {
                if (args.isEmpty) return null;
                final params = (args.length > 1 && args[1] is Map)
                    ? Map<String, dynamic>.from(args[1] as Map)
                    : <String, dynamic>{};
                _analytics.logEvent('${args[0]}', params);
                return null;
              },
            );

            // #338 사용자 속성 — callHandler('setUserProp', 'dm_variant', 'v1'|'v2')
            // 허용 목록(AnalyticsService.allowedUserProps) 밖은 조용히 무시한다.
            controller.addJavaScriptHandler(
              handlerName: 'setUserProp',
              callback: (args) {
                if (args.length < 2) return null;
                _analytics.setUserProperty(args[0], args[1]);
                return null;
              },
            );

            // Remote Config 밸런스 값 — callHandler('getRemoteConfig')
            // 미설정/오프라인이어도 기본값이 담겨 항상 유효한 맵을 반환한다.
            controller.addJavaScriptHandler(
              handlerName: 'getRemoteConfig',
              callback: (args) => _config.toJson(),
            );

            // 계정 상태 — callHandler('getAccountState')
            // { enabled, uid, linked, isAnonymous, providers[], appleAvailable }
            // 웹이 시작 시 폴링(익명 로그인 완료 대기)하고, 배지·계정 모달·권유 트리거에 쓴다.
            controller.addJavaScriptHandler(
              handlerName: 'getAccountState',
              callback: (args) => _ranking.accountState(),
            );

            // 계정 연결 — callHandler('linkAccount', 'google' | 'apple')
            // → { ok, switched, providers, error }. switched=true면 이미 연결된 다른 계정으로
            // 전환된 것이라 웹이 cloudResync()로 재병합한다. 설계: 닉네임계정설계 Phase 2.
            controller.addJavaScriptHandler(
              handlerName: 'linkAccount',
              callback: (args) =>
                  _ranking.linkAccount(args.isNotEmpty ? '${args[0]}' : ''),
            );

            // 로그아웃 → 새 익명 계정. 로컬 세이브는 웹이 그대로 유지한다.
            controller.addJavaScriptHandler(
              handlerName: 'signOut',
              callback: (args) => _ranking.signOut(),
            );

            // 계정 삭제(App Store 5.1.1(v) / Play 정책) — 재인증 → 문서 삭제 → user.delete().
            controller.addJavaScriptHandler(
              handlerName: 'deleteAccount',
              callback: (args) => _ranking.deleteAccount(),
            );

            // 정책 링크(#454) — callHandler('openPolicy', 'privacy'|'terms', lang) → bool.
            // 허용 목록 밖이면 아무것도 열지 않는다. 시스템 브라우저로 연다.
            controller.addJavaScriptHandler(
              handlerName: 'openPolicy',
              callback: (args) async {
                final uri = policyUriFor(args.isNotEmpty ? args[0] : null,
                    args.length > 1 ? args[1] : null);
                if (uri == null) return false;
                try {
                  await InAppBrowser.openWithSystemBrowser(
                      url: WebUri.uri(uri));
                  return true;
                } catch (_) {
                  return false;
                }
              },
            );

            // 클라우드 세이브 로드 — callHandler('cloudLoad') → users/{uid}.save | null
            controller.addJavaScriptHandler(
              handlerName: 'cloudLoad',
              callback: (args) async => await _ranking.loadCloud(),
            );

            // 클라우드 세이브 저장 — callHandler('cloudSave', saveObject)
            controller.addJavaScriptHandler(
              handlerName: 'cloudSave',
              callback: (args) {
                final m = (args.isNotEmpty && args[0] is Map)
                    ? Map<String, dynamic>.from(args[0] as Map)
                    : <String, dynamic>{};
                if (m.isNotEmpty) _ranking.saveCloud(m);
                return null;
              },
            );
          },
          onLoadStop: (controller, url) async {
            // WebView에서 env(safe-area-inset-*)가 0으로 나오는 환경 대비:
            // Flutter MediaQuery의 실제 안전영역(노치/다이나믹 아일랜드)을 CSS 변수로 주입.
            // 이후 인셋이 바뀌면 didChangeDependencies가 다시 넣는다(#474).
            _pageReady = true;
            await _injectSafeArea(force: true);
          },
        ),
      ),
    );
  }
}
