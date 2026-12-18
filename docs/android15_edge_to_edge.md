# Android 15 엣지 투 엣지·지원 중단 API·R8 권고 대응 (#474)

Play Console 권고 3건(바운스타워 `com.bounce.tower`)의 원인과 조치, 남는 경고를 정리한다. 작성일은 2026-12-18이다.

## 1. 결론

| 권고 | 원인 | 이번 조치 | 경고가 남는가 |
|---|---|---|---|
| 더 넓은 화면(엣지 투 엣지) 인셋 처리 | targetSdk 36이라 Android 15 이상에서는 엣지 투 엣지가 강제된다. 웹 `--safe-*` 변수는 페이지 로드 때 한 번만 넣었다 | 인셋이 바뀔 때마다 `--safe-*`를 다시 넣도록 했다(`lib/main.dart`) | 앱 쪽 조치는 끝났다. Play 재검사 결과는 대표가 확인한다 |
| `setStatusBarColor`·`setNavigationBarColor`·`setNavigationBarDividerColor` | **Flutter 엔진**(`PlatformPlugin`, `FlutterActivity`) | 앱 코드에는 호출이 없다(0건). 엔진을 고쳐야 하는 문제다 | **남는다.** 최신 stable Flutter 3.50.3에도 같은 호출이 있다 |
| `LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES` | ① **AdMob SDK**(`play-services-ads`)의 광고 오버레이 ② 앱 스플래시 테마(`shortEdges`) | ②를 API 30 이상에서 `always`로 바꿨다 | ① 때문에 **남는다.** play-services-ads 25.5.0(최신 플러그인 9.3.0)에도 같은 코드가 있다 |
| R8 최적화된 리소스 축소 | 설정이 없었다(AGP 8.11.1) | AGP를 8.13.2로 올리고 `android.r8.optimizedResourceShrinking=true`를 켰다. release에 minify·shrink를 명시했다 | 해소될 것으로 본다(추정). AGP 9로 올리지 않고 같은 기능을 켰다 |

## 2. 기준선

- Flutter 3.41.2 (stable, 엔진 6c0baaebf7), Dart 3.11.0
- targetSdk **36**, compileSdk 36, minSdk 24
  - 근거 1: `aapt2 dump badging` 출력 `targetSdkVersion:'36'`
  - 근거 2: Flutter 기본값 `flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt:34`
- 시스템 UI: `SystemUiMode.immersiveSticky`(`lib/main.dart`)로 상태바와 내비게이션 바를 숨긴다. 세로로 고정한다(portraitUp·portraitDown).
- 광고: 전면 광고와 보상형 광고만 쓴다. 배너는 없다.

## 3. 지원 중단 API 출처 분류 (mapping 역추적)

Play가 알려 준 시작 위치 `C.I.p`, `X0.d.s`, `X0.d.t`를 1.1.3+9 AAB로 확인했다.

- 대상: `build/app/outputs/bundle/release/app-release.aab`(2026-12-18 09:49 빌드)
- 방법: AAB의 dex를 `dexdump -d`로 풀어 호출 위치를 찾았다. AAB 안의 `BUNDLE-METADATA/.../proguard.map`(82,153,967 B)으로 원래 이름을 되돌렸다.

| 난독화 위치 | 하는 일 | 원래 위치 | 출처 |
|---|---|---|---|
| `C.I.p` | `Window.setStatusBarColor`, `Window.setNavigationBarColor` 호출, `X0.d.s` 호출 | `io.flutter.plugin.platform.PlatformPlugin.setSystemChromeSystemUIOverlayStyle` (androidx `WindowInsetsControllerCompat` 인라인) | Flutter 엔진 |
| `X0.d.s` | `Window.setNavigationBarDividerColor` (API 모델 아웃라인) | `C.I.p`에서만 호출한다. 위 PlatformPlugin과 같다 | Flutter 엔진 |
| `X0.d.t` | `WindowManager.LayoutParams.layoutInDisplayCutoutMode` 쓰기 | `Y1.d.zzk`에서 호출한다. `Y1.d.zzk`는 `com.google.android.gms.ads.internal.overlay.zzm.zzk`, 즉 AdMob 전면·보상형 광고 오버레이다 | AdMob SDK |
| (보고 목록 밖) `O4.d.onCreate` | `setStatusBarColor` | `io.flutter.embedding.android.FlutterActivity.onCreate`. API 35 미만에서만 호출한다 | Flutter 엔진 |
| (보고 목록 밖) `Z1.L`·`Z1.M` | `layoutInDisplayCutoutMode` 읽기·쓰기 | `com.google.android.gms.ads.internal.util.zzw` / `zzx` | AdMob SDK |

라이브러리 최신 버전에서 해결됐는지도 확인했다.

- **Flutter 엔진**
  - 로컬 3.41.2 소스: `engine/.../PlatformPlugin.java:480,514,520`에서 호출한다. 메서드 자체에 `@Deprecated` 주석이 붙어 있다.
  - GitHub `flutter/flutter`의 `stable` 브랜치: 2026-12-18 기준 3.50.3(2026-12-10)이다. `PlatformPlugin.java`에 `setStatusBarColor`가 그대로 있다. `FlutterActivity.java:821`도 API 35 미만에서 호출한다.
  - → Flutter를 올려도 이 경고는 사라지지 않는다.
- **AdMob SDK**
  - Gradle 캐시의 AAR을 비교했다. `play-services-ads` 25.3.0(현재, google_mobile_ads 9.0.0)과 25.5.0(google_mobile_ads 9.3.0 최신) 모두 `gms/ads/internal/overlay/zzm.class`와 `gms/ads/internal/util/zzx.class`에 `layoutInDisplayCutoutMode`가 있다.
  - → google_mobile_ads를 올려도 해소되지 않는다. 그래서 **올리지 않았다**(PRD T5 조건). UMP 4.0 변경 위험만 생긴다.
- **이번 빌드(1.1.4+10, AGP 8.13.2)를 다시 스캔한 결과**
  - 지원 중단 API 호출 위치는 Flutter 엔진(`PlatformPlugin`, `FlutterActivity`)과 AdMob(`overlay.zzm`, `util.zzx`)뿐이다.
  - 앱 코드(`lib`, `MainActivity.kt`)에는 0건이다.

**정리**: 남는 경고는 Flutter 엔진과 AdMob SDK가 고쳐야 없어진다.

- Flutter 엔진 쪽은 API 35 이상에서 위 색상 API를 호출해도 효과가 없다(Android 문서).
- AdMob 오버레이가 쓰는 컷아웃 값은 Android 15에서 `always`로 해석된다(추정).
- 그래서 사용자 화면에는 영향이 없다고 본다(추정).

해소 조건은 다음과 같다.

- Flutter: `PlatformPlugin`이 `setStatusBarColor` 대신 `WindowInsetsControllerCompat`만 쓰는 stable 버전이 나와야 한다.
- AdMob: 이 코드가 제거된 SDK 버전이 나와야 한다.

분기마다 다시 확인한다(아래 6장 명령).

**#478 재확인 (2026-12-18, Flutter 3.50.3, engine c2f14115ad, AGP 9.3.1)**

- 엔진 소스: `PlatformPlugin.java`에 아래 호출이 그대로 남아 있다. 줄 번호만 바뀌었다.
  - `:537` `setStatusBarColor`
  - `:578` `setNavigationBarColor`
  - `:592` `setNavigationBarDividerColor`
- `FlutterActivity.java:822`도 API 35 미만에서 `setStatusBarColor`를 호출한다.
- AGP 9.3.1로 만든 AAB도 `dexdump` + `proguard.map`으로 다시 스캔했다.
  - 출처는 Flutter 엔진(`PlatformPlugin`, `FlutterActivity`)과 AdMob뿐이다.
  - 앱 코드(`com.bouncetower`)는 0건이다.
- → Flutter 3.50.3으로 올려도 이 권고는 해소되지 않는다. 자세한 내용은 `docs/upgrade_flutter350_agp9.md` 8장.

## 4. 변경 내용

### 4-1. 디스플레이 컷아웃 모드 (`android/app/src/main/res/values*/styles.xml`)

| 폴더 | API | 이전 | 이후 | 이유 |
|---|---|---|---|---|
| `values`, `values-night` | 24~27 | shortEdges | (항목 없음) | 이 속성은 API 28에 생겼다. 이 버전에서는 원래 무시되므로 동작 변화가 없다 |
| `values-v28`, `values-night-v28` (새로 만듦) | 28~29 | (base 상속) shortEdges | shortEdges | `always`는 API 30에 생겼다. 이 버전에서 shortEdges는 지원 중단이 아니다. 빼면 몰입 모드 세로 화면 위쪽에 노치 높이만큼 띠가 생긴다 |
| `values-v30`, `values-night-v30` (새로 만듦) | 30 | shortEdges | **always** | 세로 고정 앱이라 동작은 같다 |
| `values-v31`, `values-night-v31` | 31 이상 | shortEdges | **always** | Android 15에서 지원 중단된 값을 쓰지 않는다 |

- 빌드 결과물로 확인했다. `aapt2 dump resources` 기준 `LaunchTheme`의 `0x01010586`(windowLayoutInDisplayCutoutMode) 값은 v28=1(shortEdges), v30·v31=3(always)이다.
- **주의**: `dart run flutter_native_splash:create`는 `values*`의 LaunchTheme에 `shortEdges`를 다시 쓴다(`flutter_native_splash-2.4.7/lib/android.dart:445-449`). 실행 후 위 표대로 되돌린다. `pubspec.yaml` 스플래시 주석에도 적어 두었다.

### 4-2. 안전영역 재주입 (`lib/main.dart`)

- `safeAreaJs(EdgeInsets)`: `--safe-top/bottom/left/right` 주입 JS를 만드는 함수다. 기존 문자열을 함수로 뺐다.
- `_injectSafeArea({force})`: 페이지 로드가 끝난 뒤에만 넣는다. 값이 같으면 다시 넣지 않는다.
- `didChangeDependencies`에서 `MediaQuery.paddingOf(context)`에 의존을 걸었다. 안전영역이 바뀔 때마다 다시 넣는다.
  - 대상 상황: 컷아웃 위치 변경(180° 회전), 멀티윈도우, 폴더블 등
  - `onLoadStop`에서는 강제로 다시 넣는다(새 페이지는 CSS 변수가 초기화되므로).
- `padding`과 `viewPadding` 중 **`padding`을 유지했다.**
  - 엔진은 컷아웃 안전영역을 padding에 합친다(`FlutterView.java:785-804`). 그래서 immersiveSticky 상태에서도 top=컷아웃 높이(에뮬레이터 48dp)가 들어온다.
  - `viewPadding`은 키보드가 열려도 하단 값을 유지한다. `adjustResize`로 WebView가 이미 줄어든 상태라 여백이 두 번 들어간다. 기존 동작과 같은 `padding`을 골랐다.
- debug 빌드에서만 `[safe-area] inject …` 로그를 남긴다.

### 4-3. R8 (`android/app/build.gradle.kts`, `android/settings.gradle.kts`, `android/gradle.properties`)

- `release { isMinifyEnabled = true; isShrinkResources = true }`를 명시했다. 기존 Flutter 기본값과 같은 동작이다.
- AGP 8.11.1 → **8.13.2**로 올렸다. 8.x 최신 패치다. Gradle wrapper 8.14는 그대로 쓰고, 빌드 성공으로 호환을 확인했다.
- `android.r8.optimizedResourceShrinking=true`를 켰다. AGP 8.12 이상에서 쓸 수 있고, AGP 9.0부터는 기본값이다([Android Developers Blog, 2025-09](https://android-developers.googleblog.com/2025/09/improve-app-performance-with-optimized-resource-shrinking.html)).
- FlutterFire 플러그인(google-services 4.4.4, crashlytics 3.0.6)과 Kotlin 2.2.20은 바꾸지 않았다. release 빌드와 실행 모두 문제없었다.
- **Crashlytics mapping 업로드 제한**: release에 `configure<CrashlyticsExtension> { mappingFileUploadEnabled = !forceDebugSign }`를 넣었다.
  - 그동안 debug 서명 시험 빌드(`-P debugSign=true`)도 R8 mapping을 Firebase Crashlytics로 자동 업로드했다. 흔적은 `build/app/crashlytics/release/.crashlytics-mappings-tmp`다.
  - 수정 후 debugSign 빌드의 Gradle 작업 목록에 `uploadCrashlyticsMappingFileRelease`가 없고, 위 폴더도 갱신되지 않는다.
  - 스토어 업로드 빌드(key.properties 사용)는 예전처럼 업로드한다.

### 4-4. 버전

`pubspec.yaml`을 1.1.3+9에서 **1.1.4+10**으로 올렸다.

## 5. R8 결과 (release APK, `-P debugSign=true`, 같은 Dart·리소스 코드)

| 항목 | AGP 8.11.1 (이전) | AGP 8.13.2 + 최적화된 리소스 축소 | 차이 |
|---|---|---|---|
| APK 크기 | 55,292,048 B | 55,001,452 B | −290,596 B (−0.53%) |
| `resources.arsc` | 674,144 B | 508,948 B | −24.5% |
| APK 안 `res/` 파일 수 | 455 | 340 | −115 |
| 리소스 항목 수(aapt2) | 1,954 | 1,487 | −467 |
| dex 합계 | 10,089,496 B | 9,997,632 B | −0.9% |

- APK의 대부분은 Flutter 엔진 `.so`와 `assets/www`다. 그래서 전체 크기 감소는 작다.
- 이름으로 참조하는 리소스가 남아 있는지 확인했다. 알림 아이콘 `@mipmap/ic_launcher`, `drawable/launch_background`, `android12splash`, `xml/locales_config`, `color/brand_bg` 모두 남아 있다.

## 6. AGP 9 조사 (진행 안 함, 권고: **보류**)

- Play 권고의 실제 요구는 "최적화된 리소스 축소"다. 이 기능은 AGP 8.13.2에서 속성으로 이미 켰다. 따라서 AGP 9로 올려서 이번 권고에 더 얻는 것은 없다(추정).
- AGP 9에서 바뀌는 점은 다음과 같다([Flutter: Migrate to AGP 9](https://docs.flutter.dev/release/breaking-changes/migrate-to-agp-9), [Flutter: built-in Kotlin](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin), [AGP 9.0 release notes](https://developer.android.com/build/releases/agp-9-0-0-release-notes)).
  - Kotlin이 AGP에 내장되고 기본으로 켜진다. 앱의 `id("kotlin-android")` / `org.jetbrains.kotlin.android`를 빼고 built-in Kotlin으로 옮겨야 한다. Flutter의 KGP 임시 지원은 나중에 없어진다.
  - AGP 9는 새 DSL 인터페이스만 읽는다. `kotlinOptions { jvmTarget }`처럼 예전 DSL은 바꿔야 한다.
  - Flutter 3.50 템플릿의 기본은 AGP 9.3.1이다. AGP 10은 Flutter가 아직 지원하지 않는다.
- 이 앱에 필요한 일은 다음과 같다(추정).
  1. Flutter 3.41.2 → 3.50.x 업그레이드. 3.41의 Gradle 플러그인은 AGP 9 수동 마이그레이션 단계였다.
  2. built-in Kotlin 전환과 DSL 수정
  3. 플러그인 호환 확인: FlutterFire 6종 세트, `flutter_inappwebview`, `google_mobile_ads`, `flutter_local_notifications`, `google_sign_in`의 AGP 9·built-in Kotlin 지원 여부
  4. Gradle 9.x wrapper. Owned paths 밖이다.
- 위험도는 **높음**이다. Firebase 세대 호환 문제(`pubspec.yaml` 주석)와 iOS 빌드 영향(Flutter 업그레이드)이 함께 걸린다.
- 권고: Flutter 업그레이드 업무와 묶어 별도로 진행한다. 이번에는 보류한다.

## 7. 검증

에뮬레이터 `emulator-5554`(Pixel 6 프로필, API 33)에서 확인했다. **API 35 이미지는 없다**(`~/Library/Android/sdk/system-images/`에 android-29·30·33만 있다). 그래서 API 35 확인은 남아 있다.

| 시나리오 | 결과 |
|---|---|
| tall 컷아웃 에뮬레이션(상단 126px) + 제스처 내비, profile 빌드 | 홈 계정 배지·코인, 게임 중 점수·목숨이 컷아웃 아래에 있다 |
| 위에서 쓸어내려 시스템 바를 잠깐 띄움 | 바가 위에 겹쳐 나타나고 인셋은 그대로다(재주입 없음). 레이아웃도 그대로다 |
| 3버튼 내비 | 몰입 모드로 바가 숨는다. 하단 Shop·Daily·Ranking이 가려지지 않는다 |
| 180° 회전(portraitDown, 컷아웃이 아래로 감) | debug 로그 `inject EdgeInsets(0.0, 0.0, 0.0, 48.0)` → 되돌리면 `inject EdgeInsets(0.0, 48.0, 0.0, 0.0)`. 화면 위·아래 여백도 따라 바뀌었다(재주입 확인). 이전 코드였다면 top 48 / bottom 0 그대로 남았다 |
| 닉네임 입력(키보드) | 몰입 모드라 하단 인셋이 원래 0이어서 값 변화가 없고, 재주입도 없다(정상) |
| release APK(R8 + 최적화된 리소스 축소), API 33 | 실행 1.97초, 크래시와 `Resources$NotFoundException`이 없다. 게임 시작과 HUD가 정상이다 |

- 확인 뒤 에뮬레이터 설정을 원래대로 돌려놨다(컷아웃 없음, 제스처 내비, 자동 회전).
- 전면·보상형 광고의 닫기 버튼(AC-4)과 API 34·35 화면은 QA 단계에서 확인한다.

## 8. 다시 확인하는 방법

```sh
# 1) 앱 코드에 지원 중단 API가 없는지 (0건이어야 함)
grep -rnE "setStatusBarColor|setNavigationBarColor|setNavigationBarDividerColor|LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES|statusBarColor|systemNavigationBarColor" lib android/app/src/main
# 2) 빌드 결과물에서 호출 위치와 원래 이름 (release APK + mapping)
flutter build apk --release -P debugSign=true
#    dexdump -d classes*.dex에서 "Landroid/view/Window;.setStatusBarColor:" 등을 찾고,
#    build/app/outputs/mapping/release/mapping.txt에서 "<원래> -> <난독화>:" 줄로 되돌린다.
# 3) AdMob SDK 새 버전 확인: ~/.gradle/caches/.../play-services-ads/<ver>/*.aar의 classes.jar에서
#    grep -l layoutInDisplayCutoutMode
```

- 테스트 초안은 `docs/qa/0474_edge_to_edge_test.dart.draft`에 있다(`test/`는 이번 업무의 owned paths 밖이다). 다룬 검사는 다음과 같다.
  - `safeAreaJs`
  - API 레벨별 컷아웃 모드
  - 앱 코드 지원 중단 API 0건
  - R8 설정
- `test/edge_to_edge_test.dart`로 옮기면 바로 돌아간다.

## 9. 대표 작업 체크리스트

- [ ] 1.1.3+9(업로드 대기)를 건너뛰고 1.1.4+10으로 바로 대체할지 결정
- [ ] 업로드 키 서명 AAB 빌드(`flutter build appbundle --release`, key.properties 필요)와 실제 광고 ID 확인(release-preflight)
- [ ] Play 업로드와 프로덕션 반영. 반영 후 며칠 지나 Play Console 권고를 다시 확인한다.
  - 예상: R8 권고는 해소, 지원 중단 API 권고는 Flutter·AdMob 출처라 남는다.
- [ ] Android 15 실기기(또는 API 35 에뮬레이터 이미지 설치 후)에서 홈·게임·모달·광고 닫기 버튼 확인
- [ ] 남는 지원 중단 API 경고를 받아들일지 결정
- [ ] AGP 9 + Flutter 3.50 업그레이드를 별도 업무로 진행할지 결정(6장)
