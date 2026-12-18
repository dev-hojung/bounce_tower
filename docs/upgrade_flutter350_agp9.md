# #478 Flutter 3.50.3 · AGP 9.3.1(built-in Kotlin) · Gradle 9.5.0 업그레이드 시험

- 날짜: 2026-12-18
- 작업 공간: `~/develop/trials/bounce_tower_478`(git worktree, detached `dc5de29`)에서만 시험했다. 시험 시작 시 #474의 커밋 안 된 변경을 그대로 옮겨 두었다. main 작업 트리와 공용 Flutter SDK(`/opt/homebrew/bin/flutter` = 3.41.2)는 바꾸지 않았다.
- 시험 SDK: `~/develop/sdks/flutter-3.50.3` (Flutter 3.50.3, framework 493b58a7f9, engine c2f14115ad / revision 9512202666, Dart 3.14.3)
- 변경 diff: v3 `docs/upgrade_0478/0478_v3_full_dc5de29.diff`(base `dc5de29`). main 채택용은 `0478_upgrade_v2_main6c7ffd5.diff` + `0478_v3_observability.diff`. main 코드에는 아무것도 반영하지 않았다
- **v3(QA 2차 불합격 반영, 13~14시)**: base를 `dc5de29`로 되돌렸다. main의 `lib/ads.dart` 변경을 빼서 patch로 옮겼다. iOS release 빌드는 기준선과 업그레이드 둘 다 **exit 0**이다(시험 빌드 dSYM 업로드 가드). 알림 권한 허용·거부와 실제 수신, Remote Config fetch를 확인했다. 아래 0-v3장
- **v2(QA 재검수 반영, 같은 날 12시대)**: worktree 기준을 main `6c7ffd5`로 옮기고(`git reset 6c7ffd5`, 파일 유지) lock 파일을 포함한 diff를 다시 만들었다. 깨끗한 트리에 그 diff만 적용해 다시 빌드·회귀했다. 아래 0장이 v2 요약이다.

## 0-v3. QA 2차 불합격 반영 (v3, 같은 날 13~14시)

**기준을 지시 base `dc5de29`로 되돌리고 main은 시험 전 상태로 되돌렸다.**
- main 작업 트리: `lib/ads.dart` 변경을 되돌렸다(`git checkout -- lib/ads.dart`). 지금 main에 남은 #478 변경은 `docs/`뿐이다.
- 이전 worktree(`6c7ffd5` 기준)는 지웠다(`worktree remove --force`). 같은 경로에 `dc5de29` detached worktree를 새로 만들었다.
- 시험 코드는 모두 patch로만 남긴다(`docs/upgrade_0478/`).

| 파일 | 내용 | base | SHA-256 |
|---|---|---|---|
| `0478_v3_isolation_dc5de29.diff` | 시험 격리 장치 5종(아래 표). 기준선 빌드에 썼다 | `dc5de29` | `531f1865…3ed50` |
| `0478_v3_full_dc5de29.diff` | 격리 장치 + 업그레이드(AGP 9.3.1·Gradle 9.5.0·built-in Kotlin·keep 규칙·SPM 끄기·lock 2종). 13개 파일 | `dc5de29` | `36f72bbf…9538d` |
| `0478_v3_observability.diff` | 격리 장치 중 `lib/`·`project.pbxproj` 부분만 | `dc5de29`·`6c7ffd5` 둘 다 적용됨 | `7193ab4d…bc7b0ce` |
| `0478_v3_notif_receiver_probe.diff` | 알림 수신기 선언(확인용, 아래 R5) | `dc5de29` | `ba5253d1…3518b9` |
| `0478_upgrade_v2_main6c7ffd5.diff` | v2 업그레이드 diff(이름만 바꿈). main 채택용 | `6c7ffd5` | `944ebdd8…a9151b` |

`git apply --cached --check` 결과(임시 index, 작업 트리 무변경): `dc5de29`에 full·isolation 둘 다 OK. `6c7ffd5`에서는 full·isolation이 `android/app/build.gradle.kts:1`에서 실패한다. #474가 같은 Crashlytics 블록을 이미 넣었기 때문이다. `6c7ffd5`에는 v2 diff와 observability diff가 둘 다 OK다(서로 다른 파일만 건드림).

**격리 장치 (스토어 빌드 동작은 바꾸지 않음)**

| 장치 | 켜는 방법 | 스토어 빌드(define 없음)에서 | 근거 |
|---|---|---|---|
| 테스트 광고 강제 `lib/ads.dart` | `--dart-define=BT_FORCE_TEST_ADS=true` | 실제 단위 그대로 | 단위 테스트 4건, `libapp.so`·iOS `App`에서 실제 0 / 테스트 2 |
| iOS dSYM 업로드 가드 `project.pbxproj` FlutterFire 단계 맨 앞 | 같은 define(`DART_DEFINES`를 base64 디코드해 `BT_FORCE_TEST_ADS=true`가 있으면 `exit 0`) | 업로드 단계 그대로 실행 | `v3_dsym_guard_check.sh`(실제 스크립트를 꺼내 flutterfire를 stub으로 바꿔 실행): Flutter define만 있음·define 없음·`=false` → **stub 호출**, `=true` → 건너뜀. 실제 빌드 로그 2건에 `note: … skipping Crashlytics dSYM upload (#478)` |
| Android mapping 업로드 가드 `build.gradle.kts` | `-P debugSign=true` | 업로드 | #474와 같은 블록. `gradlew --dry-run`: debugSign이면 `uploadCrashlyticsMappingFileRelease`가 작업 그래프에 없고, 속성이 없으면 있음 |
| Remote Config 비식별 로그 `lib/remote_config.dart` | 항상(`[rc] fetch=ok status=… activated_new=… remote_keys=n/14` / `fetch=fail type=…`) | 로그 한 줄만 추가 | 값·키 이름·ID는 찍지 않음 |
| 알림 수신 확인 훅 `lib/notifications.dart`·`lib/main.dart` | `--dart-define=BT_NOTIF_SMOKE=true` | 실행 안 됨(`const bool` 분기) | 권한 요청 후 출시 알림과 같은 채널·`inexactAllowWhileIdle`로 60초 뒤 id 9478 1건. 서버·Firebase 쓰기 없음 |

**v3 빌드 결과** (`/tmp/bt478c/out/`, 재부팅 시 삭제. 모두 `--dart-define=BT_FORCE_TEST_ADS=true`, Android는 `-P debugSign=true`)

| 결과물 | SDK / AGP / Gradle | 종료 코드 | 시간 | 크기 | SHA-256 |
|---|---|---|---|---|---|
| 기준선 AAB (isolation) | 3.41.2 / 8.11.1 / 8.14 | 0 | 2분 39초 | 54,968,772 B | `e6004893501941e009a68dadf661d941ec0842a8046c5e025a27ca6b0a2365d2` |
| 기준선 APK | 〃 | 0 | 15초 | 55,288,568 B | `724f2a06af8abe54a72c314f648abccec5db8438510dca84449904b645b68d20` |
| 기준선 iOS `Runner.app.zip` | 3.41.2 / Xcode 27.2 / CocoaPods 1.16.2 | **0** (`** BUILD SUCCEEDED **`) | 3분 48초 | 22,780,805 B | `0c7536e1c7b62a8eaada3e3f7c1bfff2e7c881d864c5a28346a8a0fdd87a0c5d` |
| **업그레이드 AAB (full)** | 3.50.3 / 9.3.1 / 9.5.0 | 0 | 2분 49초 | 61,630,028 B | `f3e4241d36b41874a0c3c6a4d4c8f99389296ca512cedfb5d854a3bb50d541b3` |
| **업그레이드 APK** | 〃 | 0 | 21초 | 56,035,223 B | `8541828d69d9a27630edce791a612f3226372794e5864727ccd983060704a3c2` |
| **업그레이드 iOS `Runner.app.zip`** | 3.50.3 / Xcode 27.2 / CocoaPods 1.16.2 | **0** (`** BUILD SUCCEEDED **`, `✓ Built … Runner.app (66.4MB)`) | 5분 2초 | 22,898,818 B | `02e760172359c6a1c37a45bf4b3068c747ef04a7b3dbe0ef1dce960971fba5c2` |
| 업그레이드 iOS `App.framework/App` / `Runner` | | | | | `d755085b…8e46` / `35a64892…dca9b90` |
| 에뮬레이터용 APK (full + `BT_NOTIF_SMOKE`, `--build-name=1.1.4 --build-number=10`) | 3.50.3 | 0 | | 56,035,223 B | `8a378449f79ab95c4d555b91187d8c153d1af519b49c2169b20808e8178feaad` |
| 에뮬레이터용 기준선 APK (같은 옵션) | 3.41.2 | 0 | | | `631b49edabdfb626a7749f8bb175ec44a9d295dfd51728ceb78e4d391bc4016c` |
| 수신 확인 APK (full + receiver probe, 같은 옵션) | 3.50.3 | 0 | | | `4f5d0fcf0ffc2216416633b69324f8f3b52a27ac9611c13cd3c040e1eb5fa19a` |

- 에뮬레이터는 `ro.build.type=user`라서 versionCode 10(이미 설치됨)보다 낮은 9를 설치할 수 없다(downgrade 불가). 그래서 에뮬레이터용만 버전을 덮어써 따로 빌드했다. 소스는 같다.
- `aapt2`: 업그레이드 APK는 `com.bounce.tower` / versionCode 9 / 1.1.3 / targetSdk 36이다. 기준선과 같다. iOS는 `com.bounce.tower` 1.1.3(9), MinimumOSVersion 15.0이다.
- 광고 단위 문자열: 기준선·업그레이드·에뮬레이터용 APK 3개 ABI, 기준선·업그레이드 iOS `App`이 모두 **실제 0 / 테스트 2**다.
- 업그레이드 AAB는 기준선 대비 +12.1%다. 원인은 v1 4장과 같다(디버그 심볼 메타데이터와 엔진 .so 증가).
- `customAuthDomain`·iOS `FlutterError` 중복 준수 오류는 모든 로그에서 0건이다. KGP 경고는 그대로다(Firebase 5종·flutter_timezone).
- `pubspec.lock`의 SHA-256은 `49c76078…57e4c1`로 v2와 같다. google_sign_in_android 7.2.20 / shared_preferences_android 2.5.5 / webview_flutter_android 4.14.1이다.
- 3.50.3: `flutter test` `00:02 +215: All tests passed!`(초안 `ad_units_test` 포함), `--dart-define=BT_FORCE_TEST_ADS=true test/ad_units_test.dart` `+4: All tests passed!`. `flutter analyze`는 info 2건으로 **exit 1**, `--no-fatal-infos`면 exit 0이다.
- 3.41.2(isolation): `flutter analyze` `No issues found!`, `flutter test` `00:02 +211: All tests passed!`

**flutterfire_cli와 Dart 3.14**: 공용 `~/.pub-cache`는 건드리지 않았다. 따로 둔 `PUB_CACHE=/tmp/bt478c/firecache`에 3.50.3 Dart로 `dart pub global activate flutterfire_cli 1.4.1`을 했고, `flutterfire --version`이 `1.4.1`로 정상 실행됐다(v2의 "Invalid kernel binary format version"이 해소됨). 다만 이어서 실행한 `upload-crashlytics-symbols --help`가 "There is a new version of flutterfire_cli available (1.5.0). Would you like to update? (y/n)"라는 대화형 질문에서 멈춰 중단했다. TTY가 없는 Xcode 빌드 단계에서 이 질문이 어떻게 동작하는지는 확인하지 못했다(추정: 건너뜀). 실제 업로드 경로는 외부 효과라서 시험하지 않았다. 시험 빌드는 위 가드로 이 단계를 건너뛴다.

**v3 회귀 (API 33 `emulator-5554`, `adb devices` 1대)**. 증거 원문은 `docs/upgrade_0478/v3_regression_evidence.txt`에 있다.

| ID | 결과 |
|---|---|
| R1 실행 | 6회 실행(설치 3회 포함)에서 FATAL 0건, crash 버퍼 0건. WorkDatabase 크래시도 재발하지 않았다(keep 규칙) |
| R2·R3 WebView·브리지 | 홈(닉네임·코인·BEST 73·Daily 배지) 정상 |
| R4 광고 | 실행마다 `[ads] unit_set=test`. 노출·보상 화면 증거는 v2와 같다(`lib/ads.dart`가 같은 코드). 새 판을 하면 운영 랭킹에 점수를 쓰게 되어 이번에는 하지 않았다 |
| **R5 권한 거부** | `pm revoke` + `clear-permission-flags user-set user-fixed`(이 앱 패키지만, `pm clear` 없음, 새 계정 없음) → 시스템 대화상자(`v3_r5_perm_dialog.jpg`) → "Don't allow" → `result=6`, `[notif-smoke] permission=denied`, 알림 0건 |
| **R5 권한 허용** | 같은 초기화 → "Allow" → `result=4`, `[notif-smoke] permission=granted` |
| **R5 실제 수신** | ⚠️ **기존 버그 발견**(업그레이드와 무관). 앱 매니페스트에 flutter_local_notifications의 `ScheduledNotificationReceiver`가 **선언돼 있지 않다**(`pm query-receivers` → "No receivers found"). 그래서 알람은 울리지만(broadcast history에 기록, 처리 0ms) 알림이 게시되지 않는다. 기준선(3.41.2/AGP 8.11.1) APK에서도 똑같이 재현했다. **출시 중인 Android 앱의 19시 출석·복귀·주간 알림이 표시되지 않았을 가능성이 높다(추정, 운영 기기 확인 필요)**. 플러그인 README(22.0.1 `README.md:383-392`)가 앱에 선언하라고 요구하는 항목이다. 확인용으로 `0478_v3_notif_receiver_probe.diff`(수신기 2개 + `RECEIVE_BOOT_COMPLETED`)를 넣은 업그레이드 APK에서는 **14:07:38 `notification_enqueue … id 9478 channel=bt_reminders`, `dumpsys notification` NotificationRecord 1건**을 확인했다. AGP 9 R8에서도 Gson 역직렬화부터 게시까지 동작한다는 뜻이다. 매니페스트 수정은 출시 동작을 바꾸므로 이번 diff에 넣지 않았고 후속 업무로 남긴다 |
| **R7 Remote Config** | `[rc] fetch=ok status=success activated_new=true remote_keys=0/14`(13:44:55). 서버 fetch는 성공했다. 하지만 앱이 쓰는 14개 키 중 콘솔에서 내려온 값은 0개다(콘솔에 해당 키가 없거나 조건이 맞지 않음, 추정). 다음 실행부터는 1시간 캐시라 `activated_new=false`다 |
| R7 Firestore | 랭킹 Refresh → "Updated just now"(읽기). 쓰기는 하지 않았다 |
| R8 Crashlytics·Analytics | 초기화 로그(v2와 같음) |
| API 34·35, iOS 실행 | **미확인(잔여 조건)**. 이미지·AVD가 없고(AVD 생성 금지) 시뮬레이터 빌드는 디스크 부족(여유 1.7~6GB 사이에서 오르내림) |

종료 상태: 에뮬레이터에는 수신 확인 APK(1.1.4+10, 테스트 광고)가 설치돼 있고, `POST_NOTIFICATIONS granted=true`다(시작 때와 같음, user-set 플래그는 지움).

## 0. QA 재검수 반영 (v2)

| QA 요청 | 조치 | 결과·근거 |
|---|---|---|
| 1. release 시험 빌드가 실제 광고 ID를 고른다 | (v3에서 main 반영을 되돌리고 patch로 옮김) `lib/ads.dart`에 `kForceTestAds = bool.fromEnvironment('BT_FORCE_TEST_ADS')`와 `useTestAdUnits()`를 추가했다. `_AdUnits` 선택을 `!kReleaseMode` → `useTestAdUnits()`(= `!kReleaseMode \|\| kForceTestAds`)로 바꿨다. 기본값은 false라 스토어 빌드 동작은 같다. **main에 직접 반영**(업그레이드 diff와 무관하게 3.41.2에서도 쓸 수 있음) | QA 지적을 재현했다. 이전 시험 APK `f7_agp9_fix.apk`의 `libapp.so`에는 실제 단위 2개, 테스트 단위 0개가 들어 있었다. v2 APK의 3개 ABI와 v2 iOS `App.framework/App`에는 **실제 단위 0개, 테스트 단위 2개**가 들어 있다. AOT가 쓰지 않는 쪽 문자열을 지웠다 |
| 2. 테스트 광고 선택 검증 | 자동 테스트: `docs/qa/0478_ad_units_test.dart.draft`(4건, `test/`는 owned paths 밖이라 초안으로 둠. worktree `test/`에 복사해 통과 확인). 비식별 로그: 광고 첫 요청 때 `[ads] unit_set=test\|release`를 1회 남긴다(ID는 찍지 않음) | release APK 실행 3회 모두 `[ads] unit_set=test`. AdMob SDK 로그 "This request is sent from a test device." 화면에 **"Test Ad"** 라벨(`docs/upgrade_0478/v2_r4_*.jpg`) |
| 3. diff에 lock 누락 | `pubspec.lock`·`ios/Podfile.lock`을 넣어 diff를 다시 만들었다(8개 파일, SHA-256 `944ebdd875c123d37b71e0e202b727886a1a2e11538356bba5508e0106a9151b`) | 깨끗한 worktree(main `6c7ffd5` + `lib/ads.dart`)에 `git apply` → `flutter pub get` 후에도 `pubspec.lock` 해시가 그대로(`49c76078…57e4c1`)다. google_sign_in_android **7.2.20** / shared_preferences_android **2.5.5** / webview_flutter_android **4.14.1** 고정을 확인했다. main 작업 트리에도 `git apply --check` 통과 |
| 4. 완전한 patch로 재빌드·해시 | Android AAB·APK, iOS release(no-codesign) 재빌드 | 4장 v2 표. iOS는 Runner.app까지 만들어졌다. 마지막 빌드 단계(FlutterFire Crashlytics 심볼 업로드 스크립트)만 실패했다. 3장 F9 참고 |
| 5. 회귀(광고·알림·로그인·Firestore/RC·정책 링크) | API 33 에뮬레이터에서 v2 release APK로 수행 | 5장. 보상형·전면 테스트 광고의 노출·닫기·보상, 알림 예약 16건, Firestore 읽기·쓰기, 정책 링크 2건을 확인했다. Google/Apple 로그인은 출시 앱에서 꺼져 있다(`ACCT_LINK_ENABLED = false`, `assets/www/index.html:2293`). 그래서 회귀 대상이 아니다 |
| (낮음) release 블록 주석 | `build.gradle.kts` 주석을 "AGP 9부터 기본값이라 gradle.properties 속성을 뺐다"로 고쳤다(diff에 포함) | — |

## 1. 판정: **조건부 가능** (v3 유지)

> v3 요약: `dc5de29` 기준으로 다시 해도 Android AAB·APK와 iOS release가 모두 exit 0이다. 남는 조건은 1·3·4·6과 5(스토어 빌드 한정)다. 잔여 미확인은 API 34·35와 iOS 실행이다. 업그레이드와 무관한 **기존 버그**를 하나 찾았다. 예약 알림 수신기가 선언돼 있지 않아 Android 예약 알림이 표시되지 않는다(0-v3 R5).

AGP 9.3.1, built-in Kotlin(`android.builtInKotlin=true`), 새 DSL(`android.newDsl=true`), Gradle 9.5.0 조합으로 Android AAB·APK와 iOS release 빌드가 모두 성공했다. API 33 에뮬레이터에서 실행, WebView 게임, Firebase 초기화도 확인했다. 다만 아래 조건이 붙는다.

1. **임시 우회 속성 1개가 필요하다.** `android.r8.proguardAndroidTxt.disallowed=false`. `flutter_inappwebview_android` 1.1.3이 최신판(2024-10-02 게시)인데도 AGP 9에서 금지된 `proguard-android.txt`를 쓰기 때문이다.
2. **앱 keep 규칙을 추가해야 한다.** 규칙 없이 AGP 9로 release 빌드하면 **실행 직후 크래시**가 난다. WorkManager의 `WorkDatabase`(Room)를 만들지 못한다.
3. **Firebase 4.x 세대와 flutter_timezone 5.1.0은 여전히 KGP를 적용한다.** Flutter가 "앞으로는 빌드 실패" 경고를 낸다. 지금은 빌드가 되지만, Flutter를 더 올리기 전에 Firebase 5.x 세대로 세트 이동이 필요하다.
4. **iOS는 CocoaPods를 유지해야 한다.** Flutter 3.50은 Swift Package Manager(SPM)를 기본으로 켠다. 그런데 `flutter_inappwebview_ios`가 SPM을 지원하지 않는다. 그래서 `pubspec.yaml`에 `enable-swift-package-manager: false`를 넣었다.
5. **(v2 추가, v3에서 시험 빌드는 해소) iOS release 빌드의 FlutterFire 스크립트가 새 Dart에서 실패한다.** v3: 시험 빌드는 `BT_FORCE_TEST_ADS=true` 가드로 이 단계를 건너뛰어 3.50.3에서도 exit 0이다. 스토어 빌드(가드 미적용)에는 여전히 조건이다. 공용 SDK를 올릴 때 3.50.3 Dart로 `flutterfire_cli`를 다시 설치해야 한다(격리 설치로 `--version` 실행 확인). v2 원문은 다음과 같다: Runner의 마지막 빌드 단계 `FlutterFire: "flutterfire upload-crashlytics-symbols"`는 전역 `flutterfire_cli`(`~/.pub-cache/bin/flutterfire`)를 부른다. Dart 3.11로 만든 스냅샷이라 3.50.3의 Dart가 읽지 못한다("Can't load Kernel binary: Invalid kernel binary format version (expected 141, found 127)" → "Could not find bin/flutterfire.dart in package flutterfire_cli"). 공용 SDK를 올릴 때 `flutterfire_cli`를 새 Dart로 다시 설치해야 한다. 이 스크립트는 **dSYM을 Crashlytics로 업로드하는 외부 효과**가 있으므로 시험 빌드에서는 돌지 않는 편이 맞다(9장).
6. **(v2 추가) 3.50.3에서 `flutter analyze`가 종료 코드 1이다.** info 2건(`material.dart` 지원 중단)도 실패로 센다. `--no-fatal-infos`면 0이다. CI·출시 점검에서 analyze를 통과 조건으로 쓰면 `material_ui` 이전 또는 옵션 조정이 필요하다.

## 2. 최종 버전 조합

| 항목 | 기준선 (main + #474) | 시험 결과 | 근거 |
|---|---|---|---|
| Flutter / Dart | 3.41.2 / 3.11.0 | **3.50.3 / 3.14.3** | `flutter --version` |
| AGP | 8.13.2 | **9.3.1** | Flutter 3.50.3 `flutter_tools/lib/src/android/gradle_utils.dart:40` 템플릿 기본값. 지원 상한 `maxKnownAndSupportedAgpVersion = '9.4'`(`:93`) |
| Gradle wrapper | 8.14 | **9.5.0** | 같은 파일 `:34` 템플릿 기본값. 지원 상한 9.5.0(`:80`) |
| Kotlin | KGP 2.2.20 (`kotlin-android`) | **AGP 내장 Kotlin** (빌드가 고른 KGP 런타임은 2.4.10) | 빌드 로그 "Kotlin version (2.4.10)" 경고. Flutter 권장 최소는 2.4.20(`:86`) |
| JDK | 17.0.7 | 17.0.7 | `java -version`. Flutter 최소 17(`gradle_utils.dart:67`) |
| google-services / crashlytics Gradle 플러그인 | 4.4.4 / 3.0.6 | 그대로 | AGP 9에서 빌드 성공. `CrashlyticsExtension` 블록도 컴파일됨 |
| FlutterFire 6종 | core 4.14.0 · auth 6.6.1 · firestore 6.9.0 · remote_config 6.6.0 · analytics 12.5.0 · crashlytics 5.3.0 | **그대로** (세트 유지) | 각 플러그인 `android/build.gradle`에 AGP 9 분기가 이미 있다(예: `firebase_core-4.14.0/android/build.gradle:20-28`) |
| flutter_inappwebview | 6.1.5 (android 1.1.3) | 그대로 (최신) | pub.dev API: 최신 1.1.3 |
| google_mobile_ads | 9.0.0 | 그대로 | #474 판단(9.x 안에서 유지) |
| flutter_local_notifications | 22.0.1 | 그대로 | AGP 9 빌드 성공 |
| google_sign_in | 7.2.0 (android **7.2.11 → 7.2.20**) | 전이 의존성만 올림 | 7.2.11은 `kotlin-android`를 무조건 적용해 빌드 실패. 7.2.20은 적용하지 않는다 |
| shared_preferences_android | 2.4.23 → **2.5.5** | 전이 의존성만 올림 | 같은 이유 |
| webview_flutter_android | 4.12.0 → **4.14.1** | 전이 의존성만 올림 | 같은 이유 |
| iOS 배포 대상 | 15.0 | 15.0 (변경 없음) | `project.pbxproj` `IPHONEOS_DEPLOYMENT_TARGET = 15.0` |
| Xcode / CocoaPods | — | 27.2 / 1.16.2 | `xcodebuild -version`, `pod --version` |

공식 문서는 다음과 같다.
- [Flutter: Migrate to AGP 9](https://docs.flutter.dev/release/breaking-changes/migrate-to-agp-9)
- [Flutter: built-in Kotlin](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin)
- [AGP 9.0 릴리스 노트](https://developer.android.com/build/releases/agp-9-0-0-release-notes)
- [Swift Package Manager 끄기](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers#how-to-turn-off-swift-package-manager)

> 참고: Flutter 3.50.3 **새 프로젝트 템플릿**도 AGP 9.3.1을 쓴다. 그러면서도 `android.builtInKotlin=false`, `android.newDsl=false`를 기본으로 넣는다(`templates/app/android.tmpl/gradle.properties.tmpl:4,6`). 기존 프로젝트에 이 두 줄이 없으면 빌드할 때 마이그레이터가 `false`로 자동 추가한다(`lib/src/android/migrations/disable_built_in_kotlin_migration.dart`, `disable_new_dsl_migration.dart`). 이번 시험은 업무 지시대로 두 값을 `true`로 **명시**해 완전 built-in Kotlin으로 시험했다.

## 3. 단계별 결과

| 단계 | 결과 | 소요 | 오류 원문·해결 |
|---|---|---|---|
| F1 기준선 AAB (3.41.2 / AGP 8.13.2 / Gradle 8.14) | 성공 | 2분 4초 | AAB 54,670,621 B, SHA-256 `577305781632e8cfe3c9ab64233c53bd3f01cc586ac4b6794dfc9f4fc86dfc6d` |
| F2 Flutter만 3.50.3 | 따로 시험하지 않음 | — | 시간 때문에 F3·F4와 함께 시험했다. 실패 원인이 모두 AGP 9 쪽이라 분리 필요가 작았다 |
| F3 AGP 9.3.1 + Gradle 9.5.0 (마이그레이터 기본 builtInKotlin=false) | **실패** | 1분 37초 | `flutter_inappwebview_android-1.1.3/android/build.gradle:44`: "`getDefaultProguardFile('proguard-android.txt')` is no longer supported since it includes `-dontoptimize`…" → 우회: `android.r8.proguardAndroidTxt.disallowed=false`. 이 속성 이름은 AGP 9.3.1 jar의 `com/android/build/gradle/options/BooleanOption.class`에서 확인했다 |
| F4 built-in Kotlin (builtInKotlin=true, newDsl=true) | **실패** → 해결 | 22초 | `google_sign_in_android-7.2.11/android/build.gradle.kts:26`: "The 'org.jetbrains.kotlin.android' plugin is no longer required for Kotlin support since AGP 9.0." → `flutter pub upgrade google_sign_in_android shared_preferences_android webview_flutter_android`로 lock만 올려 해결 |
| F4 재빌드 AAB | **성공** | 2분 52초 | 경고: "Your app uses the following plugins that apply Kotlin Gradle Plugin (KGP): firebase_analytics, firebase_auth, firebase_core, firebase_crashlytics, firebase_remote_config, flutter_timezone. Future versions of Flutter will fail to build…" |
| F5 release APK → API 33 실행 | **실행 직후 크래시** | — | `Unable to get provider androidx.startup.InitializationProvider … Failed to create an instance of androidx.work.impl.WorkDatabase`(`docs/upgrade_0478/crash_before_keep_rule.txt`). #474의 AGP 8.13.2 release APK는 같은 에뮬레이터에서 크래시가 없었다(`android15_edge_to_edge.md` 7장). 그래서 AGP 9의 R8 동작 변화 탓으로 본다. AGP 9는 `-keep class X`만으로 기본 생성자를 지키지 않는다(strict full mode, `android.r8.strictFullModeForKeepRules`, 추정) |
| F5 해결 | **성공** | 2분 26초 | `android/app/proguard-rules.pro`에 `-keep class * extends androidx.room.RoomDatabase { <init>(); }`를 넣고 release에 `proguardFiles(...)`로 연결했다. 크래시 0건 |
| F6 iOS (SPM 기본 켜짐) | **실패** | 32초 | "Xcode failed to resolve Swift Package Manager dependencies … sandbox-exec: sandbox_apply: Operation not permitted". 원인은 이 작업 환경의 샌드박스다(추정). 앱 결함은 아니다 |
| F6 iOS (CocoaPods 유지) | **성공** | 9분 1초 | `flutter build ios --release --no-codesign` → `Runner.app` 66.4MB. Podfile.lock은 podspec 체크섬 16줄만 바뀌었고 네이티브 Pod 버전은 같다. 경고: "flutter_inappwebview_ios does not support Swift Package Manager … This will become an error in a future version of Flutter." |
| F7 최종 AAB (keep 규칙 포함) | **성공** | 1분 14초 | 61,626,468 B. 해시는 4장 |
| F8 iOS 시뮬레이터 빌드 (`build ios --simulator --debug`) | **실패 (환경)** | 10분 33초 | "accessing build database … build.db: database or disk is full". 맥 디스크 여유가 2.3GB(100%)였다. 이번 시험의 DerivedData(5.7GB)와 worktree `build/`(2.6GB)를 지워 13GB로 되돌렸다. 같은 맥을 쓰는 #479에 영향을 줄 수 있어 재시도하지 않았다 → **시뮬레이터 실행 미확인** |
| 과거 Firebase 오류 2건 재발 여부 | 재발 없음 | — | Android·iOS 빌드 로그에서 `customAuthDomain`, `FlutterError` 중복 준수 오류 0건 |
| **v2-A** 깨끗한 트리 + 완전한 diff, `flutter pub get` | 성공 | — | lock 해시 변화 없음. 3.50 도구가 `analysis_options.yaml`에 `analyzer: exclude`를 자동으로 다시 넣는다("Upgrading analysis_options.yaml to exclude build and platform directories"). owned paths 밖이라 diff에는 넣지 않았다 |
| **v2-B** AAB (`--release -P debugSign=true --dart-define=BT_FORCE_TEST_ADS=true`) | **성공** | 2분 2초 | 61,627,373 B. KGP 경고는 같다(Firebase 5종·flutter_timezone). `customAuthDomain` 0건 |
| **v2-C** APK (같은 옵션) | **성공** | 19초 | 55,973,151 B (3개 ABI). `aapt2`: `com.bounce.tower` / versionCode 10 / 1.1.4 / minSdk 24 / targetSdk 36. 기준선과 같다 |
| **v2-D** iOS (CocoaPods, 이 환경 샌드박스 안) | 실패 (환경) | 6분 43초 | `SwiftCompile … sandbox-exec: sandbox_apply: Operation not permitted`. 이전 보고의 9분 성공은 DerivedData 캐시 덕분이었던 것으로 본다(추정). 캐시는 디스크를 비우려고 지웠다 |
| **v2-E** iOS (샌드박스 해제 후 재실행) | **Runner.app 생성**, 마지막 단계 실패 | 23초(캐시) | 컴파일·링크·Pods 임베드·리소스 복사까지 성공. 마지막 `FlutterFire: "flutterfire upload-crashlytics-symbols"` 단계가 1장 조건 5의 이유로 실패했다. **업로드는 일어나지 않았다**(CLI가 뜨지 않음). Runner.app: `com.bounce.tower` 1.1.4(10), MinimumOSVersion 15.0, 64MB. `customAuthDomain`·`FlutterError` 중복 준수 0건 |

`flutter analyze`(3.50.3): **info 2건**. 내용은 `'package:flutter/material.dart' is deprecated … Use package:material_ui/material_ui.dart instead`(`lib/main.dart:4`, `test/widget_test.dart:6`)다. Material 분리(3.47부터 지원 중단)에 따른 것이다. 오류·경고는 0건이다. `material_ui` 이전은 새 의존성이 필요해 이번 범위 밖으로 둔다.
`flutter test`(3.50.3): **211개 모두 통과**.
v2: `flutter test`(3.50.3, worktree + `test/ad_units_test.dart`) `00:02 +215: All tests passed!`, `flutter test --dart-define=BT_FORCE_TEST_ADS=true test/ad_units_test.dart` `+4: All tests passed!`. `flutter analyze`는 info 2건으로 **exit 1**, `--no-fatal-infos`면 exit 0. main(3.41.2, `lib/ads.dart` 반영): `flutter analyze` "No issues found!", `flutter test` `+211: All tests passed!`.

## 4. 결과물 비교

| 결과물 | 크기 | SHA-256 |
|---|---|---|
| F1 기준선 AAB (AGP 8.13.2) | 54,670,621 B | `577305781632e8cfe3c9ab64233c53bd3f01cc586ac4b6794dfc9f4fc86dfc6d` |
| F4 AAB (AGP 9, keep 규칙 전) | 61,541,676 B | `97990715a9885cbfa4fb44d026e8160427101bab93ae12d27940f798f8f6a694` |
| F5 APK (arm64+x64, keep 규칙 포함, 에뮬레이터 설치본) | 42,685,581 B | `9e2dfa2046bb3bae7dd2de66ee8c2165f64851ea3f21ad28cef0256e733f26eb` |
| **F7 최종 AAB (keep 규칙 포함)** | 61,626,468 B | `b5b6e7d4390e98031768a766096fe59aac63f19c482f475a20878ec162baf853` |

결과물 사본은 `/tmp/bt478/out/`에 있다(`f1_base.aab`, `f4b_agp9.aab`, `f7_agp9_fix.apk`, `f4_final.aab`). 이 경로는 재부팅하면 지워진다.
위 F4·F5·F7 결과물은 **실제 광고 단위가 들어간 빌드**다(QA 지적). 회귀 증거로는 v2 결과물만 쓴다.

**v2 결과물 (완전한 diff + `--dart-define=BT_FORCE_TEST_ADS=true`)** — 사본 `/tmp/bt478v2/out/`(재부팅 시 삭제)

| 결과물 | 크기 | SHA-256 |
|---|---|---|
| v2 AAB (`v2_final.aab`) | 61,627,373 B | `76ae4e214a2115d64328f8621605a31dfab4ba93f8bb0f161c7bf5c062849361` |
| v2 APK (`v2_final.apk`, 에뮬레이터 설치본) | 55,973,151 B | `426552f8f1e437389b7af740255ba9d720c9c36fc55c1a45b889e04da35a31b7` |
| v2 iOS `Runner.app/Runner` | — | `67834bfdfc6748a9ce6357f12f4b327a5a84c48a035e3784443f69830cefd8aa` |
| v2 iOS `Runner.app/Frameworks/App.framework/App` | — | `9cb845dbae7c4508da3378dc77c9aa798887aff8c569338239089130aa1c3e5d` |
| v2 iOS `v2_Runner.app.zip` (`ditto -c -k --norsrc --keepParent`) | 22,898,492 B | `ef7e9a42ab83f208e80f574793063765ef4fffe9b68599197dc52218eb8ec104` |

v2 AAB와 이전 F7 AAB의 차이는 905 B다(광고 ID 문자열 차이 등). 크기 비교 결론은 위와 같다.

AAB가 +12.6% 커졌다(±5% 초과). 항목별 원인은 다음과 같다.
- `BUNDLE-METADATA/com.android.tools.build.debugsymbols`: +6,149,347 B. 네이티브 디버그 심볼 메타데이터라 사용자에게 내려가지 않는다.
- `base/lib/*`(엔진 .so): ABI마다 +189~265KB. Flutter 3.50 엔진이 커진 것이다.
- `base/assets`: −117KB.
- 결론: 사용자 다운로드 크기 증가는 ABI당 약 0.2~0.3MB다(추정, 압축 기준).

`aapt2 dump badging`(APK) 결과: `package: name='com.bounce.tower' versionCode='10' versionName='1.1.4'`, `targetSdkVersion:'36'`, compileSdk 36이다. 에뮬레이터 `dumpsys package` 결과도 `minSdk=24 targetSdk=36`이다. 모두 기준선과 같다.

## 5. 회귀 (에뮬레이터)

`adb devices` 결과는 `emulator-5554 device` 1대(API 33)뿐이었다. API 34·35 이미지는 없다(`system-images/`에 android-29·30·33만 있음). AVD를 만드는 일은 금지 범위라 하지 않았다.

| ID | 항목 | API 33 (release APK, debugSign, 테스트 광고 ID) | iOS |
|---|---|---|---|
| R1 | 실행·크래시 | keep 규칙 전: **크래시**. 규칙 후: 실행 성공(`am start` WaitTime 6058ms). `com.bounce.tower` FATAL 0건 | release 빌드만 성공. 시뮬레이터 실행은 디스크 부족으로 미확인 |
| R2-b | Daily 패널 | 열림·미션 목록 정상(`r3_daily_api33.png`) | — |
| R2 | WebView 게임 로드·플레이·HUD | 홈(닉네임·코인·PLAY) → PLAY → 점수 1, DEPTH 1, 목숨 3 표시(`r1_home_api33.png`, `r2_game_api33.png`) | — |
| R3 | JS 브리지 | 홈의 닉네임(Player4090)·코인(30)·Daily 배지가 네이티브→WebView로 전달돼 표시됨 | — |
| R4 | 광고·UMP | `UserMessagingPlatform` 동의 흐름 로그, `com.google.android.gms.ads.dynamite` 모듈 로드 확인. **전면·보상형 실제 노출은 미확인** | — |
| R5 | 로컬 알림 | 미확인 | — |
| R6 | Google·Apple 로그인 | 미확인 | — |
| R7 | Firestore·Remote Config | `FirebaseInitProvider: FirebaseApp initialization successful`까지 확인. 읽기·쓰기는 미확인 | — |
| R8 | Analytics·Crashlytics | `Initializing Firebase Crashlytics 20.1.0`, `FA` 초기화 로그 확인. 강제 크래시는 보내지 않았다 | — |
| R9 | 정책 링크 | 미확인 | — |

기록: 뒤로 가기 키를 누르면 시스템 바가 잠깐 보인다. 기준선과 비교하지 않았다.

### 5-2. v2 회귀 (API 33 `emulator-5554`, v2 release APK, 테스트 광고 강제)

`adb devices` 결과: `emulator-5554 device` 1대. 증거 원문은 `docs/upgrade_0478/v2_regression_evidence.txt`에 있다.

| ID | 항목 | 결과 | 증거 |
|---|---|---|---|
| R1 | 실행·크래시 | 성공. 3회 실행(설치 직후, 재시작 2회)에서 `FATAL EXCEPTION` 0건. WorkDatabase 크래시 재발 없음 | evidence 2장 |
| R2·R3 | WebView 게임·HUD·JS 브리지 | 홈(닉네임·코인·BEST) → PLAY → 점수·COMBO·DEPTH·목숨 HUD 정상. Stage 1 클리어 토스트, GAME OVER 패널(이어하기·2배 코인·Retry·Home) 정상 | uiautomator 텍스트 덤프 |
| R4-a | 보상형(이어하기) | "Watch Ad to Revive" → `AdActivity`. **"Test Ad"** 라벨, 테스트 광고 2편, "Reward granted" → X → 게임으로 돌아와 하트 1개로 이어하기 | `v2_r4_rewarded_show.jpg`, `v2_r4_reward_granted.jpg` |
| R4-b | 전면 | 무광고 3판이 지난 뒤 Retry → `AdActivity` **"Test Ad"** → X → 새 판(DEPTH 0) 시작. 정책 게이트(첫 N판 무광고, 이어하기 판 제외)도 의도대로였다 | `v2_r4_interstitial_close.jpg` |
| R4-c | UMP·광고 단위 | `[ads] unit_set=test`, "This request is sent from a test device." | evidence 2장 |
| R5 | 로컬 알림 | **예약 확인**: 앱 재시작 20초 뒤 `dumpsys alarm`에 `ScheduledNotificationReceiver` 알람 16건(출석 12-18~12-31 19:00 14건, 복귀 +2일 1건, 주간 일요일 20:00 1건)이 있었다. AGP 9 R8에서도 예약 직렬화(Gson)가 동작한다. 권한은 `POST_NOTIFICATIONS granted=true`(이전 시험에서 허용) | evidence 4장 |
| R5 미확인 | 권한 허용/거부 대화상자, 실제 수신 | 권한 요청은 "첫 보상 수령 직후 1회"(`askNotifPermissionOnce`, WebView 저장값 `notifAsked`)라 다시 띄우려면 `pm clear`가 필요하다. `pm clear`를 하면 새 익명 계정과 Firestore `users` 문서가 **운영 DB에 새로 생긴다**. 그래서 하지 않았다. 수신은 가장 빠른 예약이 19:00이고, 공용 에뮬레이터 시계는 바꿀 수 없어 확인하지 못했다 | — |
| R6 | Google·Apple 로그인 | **해당 없음**: 출시 앱에서 계정 연결 버튼이 숨겨져 있다(`ACCT_LINK_ENABLED = false`, 주석 "2026-11 출시는 연결 없이 나간다"). 계정 화면에는 삭제·정책 링크만 보였다. 네이티브 google_sign_in(7.2.20)은 빌드만 확인했다. 연결 기능을 켤 때 따로 회귀해야 한다 | 계정 모달 화면 |
| R7 | Firestore | **읽기·쓰기 성공**. 랭킹 화면이 "Updated just now"로 전체 순위를 읽었다. 이 기기 기록(BEST 0 → 73)이 서버 순위에 반영됐다(쓰기). `FirebaseAuth` 익명 사용자 토큰 리스너 로그도 있다 | 랭킹 화면(다른 사용자 닉네임이 보여 저장하지 않음) |
| R7 | Remote Config | **미확인**. `fetchAndActivate()` 실패를 조용히 삼키고 기본값을 쓰는 구조다(`lib/remote_config.dart:57-70`). release에는 로그가 없다. `log.tag.FirebaseRemoteConfig VERBOSE`로도 출력이 없었다(끝난 뒤 INFO로 되돌림) | — |
| R8 | Crashlytics·Analytics | `Initializing Firebase Crashlytics 20.1.0`, `FirebaseApp initialization successful`, FA 초기화 | evidence 2장 |
| R9 | 정책 링크 | 개인정보처리방침·이용약관 → `VIEW https://dev-hojung.github.io/...` → Chrome. 2건 모두 열렸다. Chrome 첫 실행 화면에서 뒤로 가기만 눌렀다 | evidence 5장 |
| — | API 34·35, iOS 실행 | **미확인** (이미지 없음 / 시뮬레이터 빌드는 디스크 문제로 하지 않음). 조건부 판정의 잔여 조건 | — |

시험 중 사고와 영향:
- 게임 자동 플레이 스크립트가 실수로 두 개 동시에 돌았다. 그래서 전면 광고 화면 위에 스와이프 입력이 들어갔다(텍스트 선택, 영상 일시정지). 포커스가 `AdActivity`에서 벗어나지 않았으니 광고 클릭(외부 이동)은 없었다. 테스트 광고라 무효 트래픽 영향도 없다. 수동으로 영상을 재생해 닫기 버튼까지 확인했다.
- **운영 Firestore에 시험 기록이 남았다.** 에뮬레이터 익명 계정 `Player4090`의 최고 기록 73점이 운영 전체 순위 3위에 올라 있다. 이 계정 문서는 이전 시험부터 있던 것이다. 앱의 "계정 삭제"(`lib/ranking.dart:416-417`, `users`·`scores` 문서 삭제)로 지울 수 있다. 운영 데이터 삭제라 하지 않고 대표 확인으로 남긴다.

## 6. 변경 파일 (v2 기준, 현재 이름 `docs/upgrade_0478/0478_upgrade_v2_main6c7ffd5.diff`. v3 full diff는 이 내용에 0-v3장의 격리 장치를 더해 `dc5de29` 위에 다시 만든 것)

| 파일 | 변경 |
|---|---|
| `android/settings.gradle.kts` | AGP `8.13.2` → `9.3.1`. `org.jetbrains.kotlin.android` 2.2.20 선언 제거 |
| `android/app/build.gradle.kts` | `id("kotlin-android")` 제거. `kotlinOptions { jvmTarget }` → 최상위 `kotlin { compilerOptions { jvmTarget = JvmTarget.JVM_17 } }`(3.50 템플릿과 같은 형식). release에 `proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")` 추가. `compileOptions` Java 17, desugaring, 서명 분기, `CrashlyticsExtension` 블록은 그대로다 |
| `android/app/proguard-rules.pro` (새 파일) | `-keep class * extends androidx.room.RoomDatabase { <init>(); }` |
| `android/gradle.properties` | `android.builtInKotlin=true`, `android.newDsl=true`, `android.r8.proguardAndroidTxt.disallowed=false`(우회). `android.r8.optimizedResourceShrinking=true`는 **뺐다**. AGP 9에서는 기본값이라 필요 없다 |
| `android/gradle/wrapper/gradle-wrapper.properties` | `gradle-8.14-all` → `gradle-9.5.0-all` |
| `pubspec.yaml` | `flutter: config: enable-swift-package-manager: false` |
| `pubspec.lock` | 전이 의존성: google_sign_in_android 7.2.20, shared_preferences_android 2.5.5, webview_flutter_android 4.14.1. SDK 고정 패키지: clock·matcher·meta·stack_trace·test_api·vector_math. 새로 들어온 것: jni·jni_util·listen·package_config. `sdks: dart ">=3.13.0-0"`이 되므로 **이 lock을 넣으면 3.41.2 SDK로는 빌드할 수 없다**(공용 SDK 업그레이드와 같은 시점에 넣어야 함) |
| `ios/Podfile.lock` | podspec 체크섬만 바뀜 (v2 diff에 포함) |
| `android/app/build.gradle.kts` 주석 | v2에서 고쳤다: "AGP 9부터 기본값이라 gradle.properties 속성을 뺐다" |
| `analysis_options.yaml` | 3.50 도구가 `pub get` 때마다 `analyzer: exclude: [build/**, android/**, ios/**]`를 자동 추가한다. owned paths 밖이라 **diff에서 뺐다**. 채택할 때 함께 커밋할지 대표 확인 |

v2 diff(`0478_upgrade.diff`)에 든 파일은 8개다: `android/app/build.gradle.kts`, `android/app/proguard-rules.pro`(새 파일), `android/gradle.properties`, `android/gradle/wrapper/gradle-wrapper.properties`, `android/settings.gradle.kts`, `ios/Podfile.lock`, `pubspec.lock`, `pubspec.yaml`. `lib/ads.dart`(테스트 광고 플래그)는 diff에 넣지 않고 main에 직접 반영했다. 그러면 diff를 main 커밋 뒤에도 그대로 적용할 수 있다.

## 7. 남는 우회·경고와 해소 조건

| 항목 | 종류 | 해소 조건 |
|---|---|---|
| `android.r8.proguardAndroidTxt.disallowed=false` | 우회 속성 | `flutter_inappwebview_android`가 `proguard-android-optimize.txt`로 바꾼 버전을 내면 뺀다. 지금은 최신 1.1.3(2024-10)이 마지막이라 유지보수가 멈춘 상태로 보인다(추정). WebView 플러그인 교체 검토가 필요할 수 있다 |
| KGP 적용 플러그인 경고 (Firebase 4.x 세대 5종, flutter_timezone 5.1.0) | 경고 | Firebase 5.x 세대(core 5.3.0 / auth 7.2.0 / firestore 7.3.0 / remote_config 7.2.0 / analytics 13.2.0 / crashlytics 6.2.0, `flutter pub outdated`)로 **세트 이동**. 메이저 변경이라 별도 시험이 필요하다. flutter_timezone은 최신 5.1.1 확인 필요 |
| Kotlin 2.4.10 경고 ("will soon be dropped … at least 2.4.20") | 경고 | built-in Kotlin은 AGP가 고른 KGP를 쓴다. AGP 9.3.x 패치나 9.4로 따라 올라갈 것으로 본다(추정) |
| iOS SPM 미지원 (`flutter_inappwebview_ios`) | 경고 (앞으로 오류) | 플러그인 SPM 지원 또는 WebView 플러그인 교체 |
| `material.dart` 지원 중단 info 2건 | info | `material_ui` 패키지 이전(별도 업무) |

## 8. setStatusBarColor 재확인 (#474 3장 후속)

- 엔진 소스(3.50.3, engine c2f14115ad):
  - `engine/src/flutter/shell/platform/android/io/flutter/plugin/platform/PlatformPlugin.java:537` `window.setStatusBarColor`
  - `:578` `window.setNavigationBarColor`
  - `:592` `window.setNavigationBarDividerColor`
  - `:478-479` 메서드에 `@deprecated` 설명이 있다.
  - `FlutterActivity.java:822` `window.setStatusBarColor(0x40000000)`(API 35 미만 분기)
  - 3.41.2의 줄 번호(480·514·520 / 821)에서 위치만 바뀌었고, **호출은 빠지지 않았다**.
- 최종 AAB를 `dexdump -d` + `proguard.map`으로 스캔한 결과:
  - `setStatusBarColor`: `io.flutter.embedding.android.FlutterActivity`(onCreate), `io.flutter.plugin.platform.PlatformPlugin`
  - `setNavigationBarColor`·`setNavigationBarDividerColor`: `PlatformPlugin`
  - `layoutInDisplayCutoutMode`: R8 API outline 클래스 1개(`…$$ExternalSyntheticBUOutline0`). #474에서 AdMob 오버레이로 역추적한 것과 같은 유형이다(추정)
  - **앱 코드(`com.bouncetower`) 0건**
- 결론: Flutter 3.50.3으로 올려도 Play의 "지원 중단 API" 권고는 해소되지 않는다. #474의 결론과 같다.
- 위 내용을 `docs/android15_edge_to_edge.md` 3장 끝에 "#478 재확인" 문단으로 덧붙였다. 덧붙인 시점은 이 파일이 main(`6c7ffd5`)에 커밋된 뒤다. 기존 문장은 고치지 않았다.

## 9. 채택할 때 영향

- **출시 빌드 절차**: 명령은 그대로다(`flutter build appbundle --release`). 단, Flutter 3.50.3 SDK로 빌드해야 한다. 공용 SDK(`/opt/homebrew/bin/flutter`)를 올리면 이 맥의 모든 앱(출시 준비 중 4개 + Strike Log Shorebird)이 함께 바뀐다. 그래서 **공용 SDK를 올리는 시점은 대표 결정 항목**이다. 그 전까지는 앱별 SDK 경로(fvm 등)를 권한다.
- **Shorebird**: bounce_tower에는 `shorebird.yaml`이 없어 영향이 없다.
- **Crashlytics**: 이번 시험은 모두 `-P debugSign=true`로 빌드했다. 그래서 mapping 업로드가 꺼져 있었다(`app/build.gradle.kts`의 `mappingFileUploadEnabled = !forceDebugSign`). AGP 9에서도 이 블록이 컴파일됐다.
- **iOS Crashlytics 심볼 업로드(v2 발견)**: Runner의 마지막 빌드 단계는 release 빌드마다 dSYM을 Crashlytics로 올린다(외부 효과). Android의 `-P debugSign=true` 같은 끄기 스위치가 iOS에는 없다. 공용 SDK를 올리면 먼저 `dart pub global activate flutterfire_cli`로 새 Dart용 CLI를 다시 설치해야 한다. 그렇지 않으면 iOS release 빌드가 마지막 단계에서 실패한다. 이전 보고(v1)의 iOS 성공 빌드에서 이 단계가 업로드까지 했는지는 확인하지 못했다(추정: PATH의 3.41 Dart로 CLI가 실행됐다면 업로드했을 수 있음). 시험 빌드에서 업로드를 건너뛰는 조건(예: `CODE_SIGNING_ALLOWED=NO`일 때 건너뜀)을 스크립트에 넣을지는 대표 확인 항목이다. `ios/Runner.xcodeproj`는 FlutterFire가 만든 단계라 이번에는 고치지 않았다.
- **시험용 release 빌드 명령(v2부터)**: `flutter build apk --release -P debugSign=true --dart-define=BT_FORCE_TEST_ADS=true`. `debugSign`은 서명·Crashlytics mapping만 바꾸고 광고 ID는 바꾸지 않는다. 테스트 광고는 dart-define으로만 켠다. 스토어 업로드 빌드에는 이 define을 넣지 않는다(출시 점검 때 `libapp.so`에 실제 단위가 있는지 `strings`로 확인 가능).
- **채택 순서 권고**:
  1. #474 커밋 (완료, `6c7ffd5`)
  2. (v3) 시험 관측 장치 `0478_v3_observability.diff`(테스트 광고 강제·iOS dSYM 가드·RC 로그·알림 확인 훅) 채택 여부 결정. 채택하지 않으면 시험 때마다 patch로 적용한다
  3. 공용 SDK 업그레이드 결정 → `flutterfire_cli` 재설치 → 이 diff를 main에 적용(lock 때문에 SDK와 같은 시점)
  4. API 34·35·실기기·iOS 실행 회귀(광고 노출·알림 수신·권한 대화상자)
  5. 다음 버전(1.1.5+11)으로 출시

## 10. 다른 앱 적용 가능성

| 앱 | 현재 | Firebase | WebView | 예상 변경 | 난이도 | 권고 시점 |
|---|---|---|---|---|---|---|
| Plain Cards (`plain_cards`) | AGP 8.11.1 / KGP 2.2.20 / Gradle 8.14 / kts | 없음 | 없음 | 2장과 같은 4개 파일 수정 + `proguard-rules.pro`(google_mobile_ads가 WorkManager를 끌고 오므로 같은 크래시 가능성, 추정). sqflite_android는 Java라 KGP 문제 없음 | 낮음 | iOS 출시 뒤 |
| Calm Pour Sort (`calm_pour_sort`) | 같음 | 없음 | 없음 | 같음 | 낮음 | iOS 출시 뒤 |
| Today Budget (`daily_budget_tracker`) | 같음 | 없음 | 없음 | 같음 + drift/build_runner가 Dart 3.14에서 돌아가는지 확인 | 낮음~중간 | iOS 출시 뒤 |
| Plain Focus (`pomodoro_focus_timer`) | 같음 | 없음 | 없음 | 같음 + 정확한 알람(flutter_local_notifications 22.3.3) 회귀 | 중간 | Android 정식 출시 뒤 |
| Plain Interval (`hiit_interval_timer`) | 같음 | 없음 | 없음 | Plain Focus와 같음 | 중간 | iOS 출시 뒤 |
| Strike Log (`strike_log_app`) | AGP 8.9.1 / KGP 2.1.0 / Gradle 8.11.1 / Groovy, JVM 11 | 있음 (core ^4.7.0) | 없음 | #479에서 진행 중. 작업 트리에 마이그레이터가 넣은 `builtInKotlin=false`·`newDsl=false`가 이미 있다 | 높음 | #479 결과 따름 |

공통 주의사항은 다음과 같다.
- (a) 5개 앱은 `flutter_inappwebview`를 쓰지 않는다. 그래서 우회 속성이 필요 없을 것으로 본다(추정).
- (b) `url_launcher_android`는 6.3.30이 `kotlin-android`를 적용한다. 최신 6.3.35는 적용하지 않으므로 lock을 올려야 한다.
- (c) release 실행 크래시(WorkDatabase)는 **빌드가 성공해도 실행해야만 드러난다**. 앱마다 release APK 실기동 확인이 필수다.
- (d) (v2) release 시험 빌드의 광고 ID: 5개 템플릿 앱(Plain Focus·Plain Interval·Plain Cards·Calm Pour Sort·Today Budget)은 `lib/core/ads/ad_ids.dart`에서 `String.fromEnvironment('ADMOB_MODE', defaultValue: 'test')`를 쓴다. 그래서 release 시험 빌드도 기본이 테스트 ID라 안전하다. **Strike Log**는 `lib/core/services/ads_service.dart:47,57`에서 바운스타워처럼 `!kReleaseMode`로 고른다. release 시험 빌드가 실제 광고 단위를 요청하므로 #479 release 회귀 때 같은 대응이 필요하다.
- (f) (v3) 예약 알림을 쓰는 앱은 매니페스트에 `ScheduledNotificationReceiver`가 있는지 먼저 확인한다. 그래야 업그레이드 회귀에서 '수신 안 됨'을 업그레이드 탓으로 오판하지 않는다. Plain Focus·Plain Interval은 선언돼 있고, 바운스타워는 없다(0-v3 R5). Strike Log는 flutter_local_notifications ^21.0.0을 쓰는데 매니페스트에 선언이 없다. 다만 `lib/`에 `zonedSchedule` 호출이 없어 즉시 알림만 쓰는 것으로 보인다(추정)
- (e) (v2) diff에는 `pubspec.lock`(그리고 iOS가 있으면 `Podfile.lock`)을 반드시 넣는다. 전이 의존성 고정이 빠지면 built-in Kotlin 빌드 실패가 다시 난다.

## 11. 대표 확인 필요

- [ ] 채택 여부: 이 diff를 main에 넣을지. 넣는다면 #474 커밋 뒤에 넣는다
- [ ] 공용 Flutter SDK(3.41.2)를 3.50.3으로 올리는 시점. 올리면 모든 앱이 영향을 받는다
- [ ] `flutter_inappwebview` 유지보수 중단 대응: 우회 속성 유지, 또는 WebView 플러그인 교체 검토
- [ ] Firebase 5.x 세대 세트 이동 시험 (KGP 경고 해소)
- [ ] API 35 이미지 설치와 AVD 생성은 금지 범위다. 실기기나 대표가 준비한 에뮬레이터에서 광고·알림·로그인을 회귀 확인해야 한다
- [ ] **맥 디스크 여유 부족**: 시험 중 Data 볼륨이 100%(2.3GB)까지 찼다. 이번 시험 산출물을 지운 뒤에도 97%(13GB)다. DerivedData에는 `bounce_tower` main용 4.4GB 등 오래된 빌드가 남아 있다. iOS 빌드 한 번에 5~6GB가 든다. 정리 여부는 대표가 판단한다
- [ ] iOS 시뮬레이터(또는 실기기) 실행 확인: 디스크를 확보한 뒤 `flutter build ios --simulator --debug`를 다시 실행한다
- [ ] 시험 worktree 정리: v3 worktree(`dc5de29` detached, full patch + receiver probe가 커밋 안 된 상태)는 QA 재현용으로 남겨 두었다. 끝나면 `git -C ~/develop/services/bounce_tower worktree remove --force ~/develop/trials/bounce_tower_478`. 시험 SDK `~/develop/sdks/flutter-3.50.3`은 #479와 함께 쓰므로 유지한다. 격리 CLI 캐시 `/tmp/bt478c/firecache`는 지워도 된다
- [ ] (v2) **운영 랭킹의 시험 기록 정리**: 에뮬레이터 익명 계정 `Player4090`(73점, 전체 3위)을 앱의 "계정 삭제"로 지울지
- [x] (v2→v3) iOS FlutterFire 심볼 업로드 단계: 시험 빌드 건너뛰기 가드를 patch에 넣었다(`BT_FORCE_TEST_ADS=true`일 때만 건너뜀). main 채택 여부와 공용 SDK 전환 때 `flutterfire_cli` 재설치는 대표가 정한다
- [ ] (v2) v1 iOS 성공 빌드(실제 광고 ID 빌드)가 Crashlytics에 dSYM을 올렸는지 Firebase 콘솔에서 확인(추정 위험, 영향은 심볼 파일 1건 추가 정도)
- [x] (v2→v3) 알림 권한 대화상자(허용/거부)와 실제 수신: `pm revoke`·`clear-permission-flags`와 시험 전용 훅으로 `pm clear` 없이 확인했다(0-v3 R5)
- [ ] (v3) **예약 알림 수신기 누락(기존 버그)**: `AndroidManifest.xml`에 `ScheduledNotificationReceiver`·`ScheduledNotificationBootReceiver`·`RECEIVE_BOOT_COMPLETED`를 넣는 수정(`0478_v3_notif_receiver_probe.diff`)을 다음 출시 버전에 넣을지. 출시 동작이 바뀌므로 별도 업무로 제안했다. Plain Focus·Plain Interval은 이미 선언돼 있다
- [ ] (v3) Remote Config 콘솔: fetch는 성공했지만 앱이 쓰는 14개 키 중 원격 값은 0개다. 콘솔 설정이 의도한 상태인지 확인
- [ ] (v2) 디스크: v2 iOS 빌드 전에 여유가 6.3GB까지 줄었다(#479 동시 빌드). `bounce_tower` main의 DerivedData 4.4GB(재생성 가능한 캐시)를 지우고 빌드했고, 끝난 뒤 이번 시험 DerivedData와 `build/ios`도 지웠다(종료 시점 8.8GB)
