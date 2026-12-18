# Bounce Tower (Flutter WebView + AdMob)

Helix Jump 스타일 캐주얼 게임. **Three.js 웹 프로토타입을 Flutter WebView로 래핑**하고
**네이티브 AdMob**으로 수익화한 모바일 앱(iOS/Android).

> Unity 정식 이식을 시도했으나 웹 프로토타입의 블룸/오로라 비주얼 퀄리티 재현이
> 비효율적이라, 완성된 웹 게임을 그대로 살리는 WebView 방식으로 전환했다.

## 구조

```
lib/
  main.dart              # 앱 진입점. 로컬 HTTP 서버 기동 + 풀스크린 InAppWebView + 브리지 등록
  ads.dart               # AdManager: 전면/보상형 광고 로드·노출 + UMP 동의 + 광고 계측
  ad_policy.dart         # AdPolicy: 첫 세션 금지·180초 쿨다운·세션 집계 (Strike Log와 공통 규격)
  ranking.dart           # RankingService: 익명 인증 + 계정 연결(Google/Apple) + 전체/시즌 랭킹 + 클라우드 세이브
  remote_config.dart     # RemoteConfigService: 밸런스·광고빈도·시즌 원격 조정
  notifications.dart     # NotificationService: 출석·복귀·주간마감 로컬 알림
  firebase_options.dart  # flutterfire configure 산출물
assets/www/
  index.html  # 게임 본체. CDN→로컬 vendor 경로로 교체됨(오프라인 동작)
  vendor/*.js # three.js r128 + 포스트프로세싱(블룸) 의존성 로컬 번들
```

> ⚠️ **게임 본체의 원본은 `assets/www/index.html`이다.**
> `/Users/khj/develop/bounce-tower-prototype/index.html`은 2026-06-25에서 멈춰 있어
> 닉네임·클라우드 세이브·시즌이 **들어 있지 않다**. 거기서 복사해 오면 그 기능들이
> 사라지므로, 게임 수정은 `assets/www/index.html`에서 직접 한다.
> 프로토타입은 참고용 과거 기록.

## 동작 방식

1. `InAppLocalhostServer(documentRoot: 'assets/www')`가 게임을 `http://localhost:8080`로 서빙
   (상대경로 `vendor/*.js`가 그대로 로드되도록).
2. 풀스크린 `InAppWebView`가 `index.html`을 로드.
3. `assets/www/index.html` 하단 **브리지 스크립트**가 `window.flutter_inappwebview` 존재 시
   네이티브 광고로 동작 전환(없으면 기존 웹 목업 그대로 → 브라우저 테스트 가능).

## JS ↔ Dart 브리지

브리지가 없으면(브라우저) 게임은 목업 광고·목업 랭킹·기본 밸런스로 그대로 동작한다.

| JS 호출 | Dart 핸들러 | 용도 |
|---|---|---|
| `showRewarded(placement)` → `Promise` | `AdManager.showRewarded()` | 부활 / 코인 2배 (보상형). `true`=보상완료일 때만 지급. `'noad'`(광고없음)·`false`(중도종료)는 **지급 안 함** |
| `isRewardedReady()` | `AdManager.isRewardedReady()` | 게임오버 시 광고 버튼 노출 여부(미로드면 숨김) |
| `showInterstitial()` | `AdManager.maybeShowInterstitial()` | 게임오버 후 다시하기/홈 전환 시 전면광고. `AdPolicy`: 첫 세션 금지 + 최소 180초 |
| `privacyOptionsRequired()` / `showPrivacyOptions()` | `AdManager` | UMP 광고 동의 다시 설정(계정 모달) |

> 광고 브리지 상세 규격·시퀀스: **`docs/bridge.md`**
| `setAdFree()` | `AdManager.adFree = true` | **dormant** — 광고 전용 모델이라 호출되지 않음 |
| `submitScore(best, name, seasonBest)` | `RankingService.submitScore` | 전체 랭킹 + 현재 시즌 랭킹에 최고점 제출 |
| `getLeaderboard(myBest)` | `RankingService.getLeaderboard` | 전체 상위 100 + 내 순위 (미설정 시 `null` → 목업) |
| `getSeasonLeaderboard(mySeasonBest)` | `RankingService.getSeasonLeaderboard` | 시즌 상위 100 + 내 순위 + `{seasonId, seasonIndex, endsAt}` |
| `getAccountState()` | `RankingService.accountState` | `{enabled, uid, linked, isAnonymous, providers[], appleAvailable}` — 시작 시 폴링 + 배지·계정 모달 |
| `linkAccount(provider)` → `Promise` | `RankingService.linkAccount` | `'google'`\|`'apple'` 계정 연결. `{ok, switched, providers, error}`. `switched`면 웹이 `cloudResync()`로 재병합 |
| `signOut()` → `Promise` | `RankingService.signOut` | 로그아웃 → 새 익명. 로컬 세이브 유지 |
| `deleteAccount()` → `Promise` | `RankingService.deleteAccount` | 계정 삭제(스토어 정책). 재인증 → (Apple) revoke → 문서 삭제 → `user.delete()` |
| `cloudLoad()` / `cloudSave(save)` | `RankingService.loadCloud/saveCloud` | `users/{uid}.save`에 웹 SAVE 통째 백업·복원 |
| `getRemoteConfig()` | `RemoteConfigService.toJson()` | 밸런스·시즌 설정. `ready=true`가 될 때까지 웹이 폴링 |
| `dailyClaimed(dayKey)` → `bool` | `NotificationService.onDailyClaimed` | #368 마지막 출석일을 알려 받은 날 19시 출석 알림 제외. 지급 직후·`cloudResync()` 뒤 호출 (`docs/bridge.md` §5) |

> **수익 모델: 광고 전용.** 유료 상품(IAP)은 제공하지 않는다. `setAdFree` 브리지와
> `AdManager.adFree`는 현재 호출되지 않는 dormant 코드(향후 광고제거 IAP 도입 대비 잔존).

게임 코드의 `showAd(cb)`(부활/코인2배 공통)와 `retryBtn`/`homeBtn` 클릭에 훅이 걸려 있다.

## 광고 ID (debug·profile은 항상 테스트 ID)

release 빌드는 실제 AdMob ID를 쓴다. iOS 출시 빌드는 실제 ID이고, Android는 실제 ID를
코드에 반영(2026-12-17 커밋 2cdd43c)한 빌드 1.1.3+9(dc5de29)부터다. Play 프로덕션 신청은
아직 1.1.2+7(테스트 ID)이라 교체가 대표 작업으로 남아 있다(AI 컴퍼니 `company/portfolio.md`).
개발 중 실광고 클릭은 계정 정지 위험이 있으므로 debug·profile 빌드로만 시험한다.

ID가 들어 있는 곳 (값은 이 문서에 옮겨 적지 않는다):
- `lib/ads.dart` → `_AdUnits._release*` 상수 (Android/iOS 각각)
- `android/app/src/main/AndroidManifest.xml` → `com.google.android.gms.ads.APPLICATION_ID`
- `ios/Runner/Info.plist` → `GADApplicationIdentifier`

## 빌드 / 실행

```bash
flutter pub get
flutter run -d <device>          # 시뮬레이터/실기기
flutter build apk --release      # Android
flutter build ipa                # iOS (서명 설정 필요)

# 계정 연결 웹 플로우 회귀 테스트 (목 브리지 + 헤드리스 Chrome, Flutter 불필요)
cd tool/webtest && npm i && node run.mjs
```

## 남은 작업

> 상태(2026-12-18): **iOS App Store 출시 완료**(2026-12-11 대표 보고, 스토어 버전 1.0.1 — AI 컴퍼니 #441 iTunes lookup).
> Android는 비공개 테스트 중이며 프로덕션 신청 빌드를 실제 광고 ID 빌드(1.1.3+9 또는 1.1.4+10 이상)로 바꾸는 일이 대표 작업으로 남아 있다.

- [x] 실제 AdMob 광고단위 ID 교체 — iOS 출시 빌드 완료. Android는 코드 반영·1.1.3+9 빌드 완료, Play 업로드·프로덕션 신청 교체는 대표 작업
- [x] iOS `SKAdNetworkItems` 항목 추가 (광고 어트리뷰션) — AdMob 50개
- [x] Firebase Analytics + Crashlytics
- [ ] 스토어 등록(스크린샷, 설명, 심사) — iOS 완료(App Store 출시), Android 정식 출시 대기
- [x] 소셜 로그인 코드 + 콘솔 provider·debug SHA·config 재생성·URL scheme·규칙 배포 (2026-09-17)
- [ ] upload/Play App Signing SHA-1 등록 + Apple Developer capability + 실기기 e2e. `FIREBASE_SETUP.md` 2-B
- [ ] 릴리스 키스토어 생성 → `android/key.properties`(예시 파일 참고). 없으면 debug 서명으로 폴백된다

> 수익은 **광고 전용**(전면·보상형). 유료 상품 없음. 자세한 잔여 작업은 `출시_체크리스트.md`.
> 완료: 앱 아이콘·스플래시(#81: 브랜드 배경 `#1A0E33`, 아래 "브랜드 배경색" 참고)·앱 이름, ATT 동의, 개인정보처리방침 URL, Firebase 랭킹·클라우드
> 세이브, 닉네임 UI, 로컬 알림 3종, 2주 시즌 랭킹 + 시즌 한정 스킨, Remote Config,
> 계정 연결(Google/Apple) 코드(설정 전에는 "로그인 설정이 아직 준비되지 않았어요"로 안전 실패).

## 브랜드 배경색 / 스플래시

`#1A0E33` 하나를 네 곳이 같이 쓴다. 하나만 바꾸면 앱이 켜질 때 색이 한 번 튄다.

| 위치 | 값 |
|---|---|
| `pubspec.yaml` `flutter_native_splash` (color·color_dark, android_12 포함) | `#1A0E33` |
| `android/app/src/main/res/values/colors.xml` `brand_bg` → 4개 `styles.xml`의 NormalTheme | `@color/brand_bg` |
| `lib/main.dart` `kBrandBg` (Scaffold 배경) | `0xFF1A0E33` |
| `assets/www/index.html` `html, body` 배경 | `#1A0E33` |

- 스플래시 그림은 `assets/icon/icon.png`에서 타워·공 부분만 잘라 만든다(Android 12용 1152px, 그 외 1024px).
  `pubspec.yaml` 수정 후 `dart run flutter_native_splash:create`. 실행하면 styles.xml이 다시 써지므로
  NormalTheme이 `@color/brand_bg`로 남아 있는지 확인한다(`test/splash_input_test.dart`가 검사).
- DEV 튜닝 패널(debug 빌드의 `?dev=1`)에는 밸런스 슬라이더만 둔다. 즉시 무적 같은 치트 버튼은 넣지 않는다(#81).

## 광고 계측 (Firebase Analytics, #165)

`lib/ads.dart`의 `AdEventLog` → `AnalyticsService.logEvent`로 전송한다. 모든 광고 이벤트는 `format`(interstitial/rewarded)과 `placement`를 가진다. 개인정보 파라미터는 없다.

| 이벤트 | 시점 | 파라미터 |
|---|---|---|
| `ad_request` / `ad_loaded` / `ad_load_failed` (전면) | 전면 광고 미리 로드 | `format=interstitial`, `placement=game_over`, `latency_ms` / `error_code`·`error_domain` |
| `ad_request` / `ad_loaded` / `ad_load_failed` (보상형) | 보상형 미리 로드(`_loadRewarded`) | `format=rewarded`, **`placement=preload`** (#165에서 `game_over` → `preload`), `latency_ms` / `error_code`·`error_domain` |
| `ad_impression` | 광고 노출 | `format`, `placement` (보상형: `revive` / `coin_double`, v2부터 `daily_bonus`) |
| **`ad_reward_earned`** (#165 신규) | 보상형 `onUserEarnedReward` — show 1회당 **최대 1건**(콜백 중복은 1건) | `format=rewarded`, `placement` |
| `ad_show_failed` | 표시 실패 | `format`, `placement`, `error_code` |
| `ad_skipped` | 게이트·미로드로 건너뜀 | `format`, `placement`, `reason` |

### 보상형 완료율

```
완료율(placement P) = count(ad_reward_earned, placement=P)
                   ÷ count(ad_impression, format=rewarded, placement=P)
```

- placement별로 따로 계산한다(`revive`, `coin_double`, v2부터 `daily_bonus`). 이벤트 **건수** 기준.
- `preload`는 노출이 없어 완료율 대상이 아니다. fill(`ad_loaded ÷ ad_request`)·로드 지연(`latency_ms`)용이다.
- 분모는 반드시 `format=rewarded`로 거른다. AdMob–Firebase 연결 시 SDK가 자동 수집하는 `ad_impression`(파라미터 없음)이 섞일 수 있다(추정).
- 콘솔에서 `format`·`placement`로 나눠 보려면 이벤트 범위 커스텀 측정기준 등록이 필요하다(대표 작업, 등록 이전 데이터는 나눠 보이지 않을 수 있음(추정)).
- 참고 지표: 웹 이벤트 `revive(source=ad)`·`coin_double(source=ad)`는 보상이 실제 **적용된** 수다. `ad_reward_earned`보다 적으면 닫힘 뒤 늦게 온 콜백 등 "받았지만 반영 안 된" 경우다.

### placement 변경 영향 (#165)

이 버전부터 보상형 `ad_request/ad_loaded/ad_load_failed`는 `placement=preload`로 들어온다. `placement=game_over`로 로드 이벤트를 세던 리포트는 수치가 줄거나 끊겨 보이므로, 앱 버전으로 나누거나 `format` 조건을 함께 건다. 전면 광고 로드는 `game_over` 그대로다.

### DebugView 확인 절차 (Android)

1. 디버그 빌드를 에뮬레이터/기기에 설치한다(`flutter run` — debug/profile은 항상 테스트 광고 ID).
2. `adb shell setprop debug.firebase.analytics.app com.bounce.tower`
3. Firebase 콘솔 → Analytics → DebugView에서 기기를 선택한다.
4. 앱 실행 → 보상형 `ad_request`·`ad_loaded`가 `placement=preload`로 오는지 확인.
5. 게임 오버 → 부활 광고 끝까지 시청 → `ad_impression{rewarded, revive}`와 `ad_reward_earned{rewarded, revive}`가 1건씩.
6. 다음 판 게임 오버 → 코인 2배 광고 끝까지 시청 → `ad_reward_earned{coin_double}` 1건.
7. 부활 광고를 중간에 닫기 → `ad_impression`만 있고 `ad_reward_earned`는 없음.
8. 끝나면 `adb shell setprop debug.firebase.analytics.app .none.`
- iOS(참고): Xcode 스킴 실행 인자에 `-FIRDebugEnabled`.
- 단위 테스트: `flutter test test/ad_reward_log_test.dart`

## Remote Config로 조정 가능한 값

콘솔에 파라미터를 안 만들어도 `lib/remote_config.dart`의 기본값으로 동작한다.
원격 값은 안전 범위로 클램프되므로 콘솔 오입력이 게임을 망가뜨리지 않는다.

| 키 | 기본 | 범위 | 효과 |
|---|---|---|---|
| `first_runs_no_ads` | 3 | 0~50 | **첫 N판은 전면광고 없음**(첫인상 보호) |
| `interstitial_every_runs` | 3 | 1~20 | 그 이후 M판마다 전면광고 1회 |
| `interstitial_gap_sec` | 180 | 180~600 | 전면광고 최소 간격(초). 회사 원칙상 180초 미만 불가(`AdPolicy`도 이중 차단) |
| `danger_max` | 0.42 | 0~0.8 | 최대 위험 발판 비율 |
| `rage_combo` | 5 | 2~30 | RAGE(무적) 발동 콤보 |
| `coin_mult` | 1.0 | 0.75~1.25 | 코인 획득 배율(이벤트용, #154 경제 보호로 축소) |
| `season_enabled` | true | — | 시즌 탭·한정 스킨 노출 |
| `season_goal` | 60 | 10~100000 | 시즌 한정 스킨 해금 점수 |
| `rotate_per_screen` | 3.12 | 2.0~5.0 | 화면 폭만큼 드래그했을 때 타워 회전량(rad). 폭 320~600px로 정규화(#161) |
| `dm_v2_enabled` | false | — | 일일 미션 v2(쉬움·보통·도전 슬롯 + 완료 보너스). false = v1 미션(롤백, #162) |
| `dm_reward_mult` | 1.0 | 0.75~1.25 | v2 미션 보상 배율(합계 125 × 배율) |
| `dm_bonus_coins` | 30 | 0~50 | v2 완료 보너스. 0이면 보너스 카드 숨김 |
| `dm_ad_bonus_enabled` | true | — | v2 선택형 광고 보너스 버튼(하루 1회, 보상형 `daily_bonus`) |
| `dm_ad_bonus_mult` | 1.0 | 0.0~1.0 | 광고 추가분 = 보너스 × 배율 |

> 시간 가드(시계 역행·시간대 역행 차단)와 자정 갱신은 RC와 무관하게 항상 켜져 있다(#162 F3·F4).

### 일일 미션 v2 롤아웃·롤백 절차 (#338, 대표 콘솔 작업)

| 단계 | 기간 | `dm_v2_enabled` 조건 | 다음 단계 기준 |
|---|---|---|---|
| 0 | 1.1.1 출시 후 3~7일 | 모두 false (v1) | 새 빌드 비율 확보, `dm_variant=v1` 기준선, 크래시 증가 없음 |
| 1 | 7일 | 앱 버전 ≥ 1.1.1 AND 무작위 백분위 ≤ 10~20% → true | 중단 기준 미해당 |
| 2 | 7일 | 50% | 같음 |
| 3 | — | 100% | 14일 비교 통과 |

- 중단·롤백(추정 기준): v2 집단의 D1·D7 또는 사용자당 일평균 `game_over`가 v1보다 10% 이상 낮음, `dm_ad_result` cancel·noad 급증 → `dm_v2_enabled=false`.
- **롤백 반영 지연:** RC는 앱 콜드 스타트 때만 가져오고 최소 간격은 1시간이다. 백그라운드 복귀로는 반영되지 않는다. 롤백한 날에는 v2를 쓴 사용자의 v1 보상이 막혀 이중 지급이 없다.
- 경제 과열 시: `dm_reward_mult`·`dm_bonus_coins`를 낮춘다(앱 업데이트 불필요).
- v1/v2 비교는 사용자 속성 `dm_variant`로 나눈다(아래 "일일 미션·상점 계측").

### 일일 미션·상점 계측 (#338)

| 이름 | 종류 | 시점 | 값/파라미터 |
|---|---|---|---|
| `dm_variant` | 사용자 속성 | RC 적용 뒤(값이 바뀔 때만 전송) | `v1` \| `v2`. Dart 허용 목록 밖은 무시 |
| `shop_open` | 이벤트 | 홈의 상점 탭 진입 | `balance` |
| `shop_buy_fail` | 이벤트 | 코인 부족으로 구매 실패(시즌 잠김 제외) | `item`, `kind`(skin/trail/theme/item), `price`, `balance`, `tier` |
| `shop_buy` | 이벤트(기존) | 구매 성공 | `item`, `kind`, `price`, `balance_after`, `tier` |

- 상점 퍼널: `shop_open` → `shop_buy` / `shop_buy_fail`.
- GA4에서 사용자 속성 `dm_variant`, 이벤트 파라미터 `kind`·`item`을 맞춤 측정기준으로 등록해야 나눠 볼 수 있다(대표 작업, 등록 이전 데이터는 나눠 보이지 않을 수 있음(추정)).

## 7일 출석 (#367)

- **날짜 기준:** 기기 로컬 자정. 시간 가드(`currentDayKey()`, #162 F3)를 거친 날짜를 쓰므로 시계를 되돌리거나 서쪽 시간대로 옮겨도 다시 받을 수 없다.
- **연속·끊김:** 마지막 수령일이 어제면 연속 +1, 오늘이면 받을 수 없음, 그 밖이면 끊김. 끊긴 연속은 **받기 전부터** 화면에 0일·"Day 1"로 보인다. 표시와 지급은 같은 함수 `dailyEffStreak()`를 쓴다. 저장값은 받을 때만 바뀐다.
- **7일 순환:** 보상은 `DAILY_REWARDS[streak % 7]`이다. 연속일수는 누적으로 표시한다. 7일차를 받은 당일에는 7칸이 모두 ✓이고, 다음 날 "Day 1"(8일째)부터 다시 돈다.
- **클라우드 병합:** `dailyMerge()`가 `(last, streak)` 쌍을 통째로 고른다. last가 더 늦은 쌍을 쓰고, last가 같으면 streak가 큰 쌍을 쓴다. 깨진 값과 이 기기의 오늘보다 미래인 값은 무시한다. 재설치하거나 다른 기기를 써도 연속이 이어지고, 같은 날 다시 받을 수 없다.
- **알려진 한계:**
  - L1: 시계를 앞당기면 미리 받을 수 있다. 원래 시각으로 돌아오면 그 날짜까지 잠긴다. 막으려면 서버 시간이 필요하다.
  - L2: 데일리 탭을 띄운 채 자정이 지나면 화면 전환 전까지 버튼이 갱신되지 않는다. 잘못 지급되지는 않는다.
  - L3: 클라우드를 불러오기 전에 받거나 두 기기를 같은 날 동시에 켜 두면 하루분을 두 번 받을 수 있다.
  - 계정을 연결하지 않은 익명 사용자는 재설치하면 출석 기록이 사라질 수 있다(추정).
- **회귀 시험:** `cd tool/webtest && node daily_streak_flow.mjs`(AC1~AC18, 시계 조작), `flutter test test/daily_streak_web_test.dart`.

## 로컬 알림 (#368 출석 알림 제외 규칙)

| id | 알림 | 예약 |
|---|---|---|
| 100~113 | 19시 "오늘의 출석 보상이 도착했어요 🎁" | 다음 19시부터 **14일 단발**. 이미 받은 날(로컬 날짜 ≤ `bt_daily_last`)은 뺀다 |
| 2 | 복귀 유도 | 앱 시작 +2일, 1회(시작마다 리셋) |
| 3 | 주간 미션 마감 | 일요일 20시 매주 반복 |

- 웹이 `dailyClaimed(SAVE.daily.last)`를 보내면 네이티브가 SharedPreferences `bt_daily_last`에 저장하고 id 100~113만 다시 예약한다. id 2·3은 그대로 둔다.
- 앱 시작 때도 저장값을 읽어 예약하므로, 받은 날 앱을 다시 켜도 그날 19시 알림이 되살아나지 않는다.
- 구버전의 매일 반복 id 1은 업데이트 뒤 첫 실행에 지운다. 14일 넘게 앱을 열지 않으면 19시 알림이 멈춘다(의도한 변경).
- 회귀 시험: `flutter test test/daily_reminder_test.dart`, `cd tool/webtest && node daily_notify_flow.mjs`.

## 시즌 (2주)

`2026-01-05 00:00 UTC`를 기준점으로 14일마다 시즌이 바뀐다. 시즌 점수는
`seasons/{seasonId}/scores/{uid}`에 따로 쌓이고, 전체 랭킹(`scores/{uid}`)은
명예의 전당으로 남는다. 시즌 최고점이 `season_goal` 이상이면 그 시즌 한정 스킨이
해금되며(3종 로테이션), 시즌이 지나면 획득 경로가 사라진다.

> ⚠️ 시즌 번호는 `lib/ranking.dart`와 `assets/www/index.html`이 **각자 독립 계산**한다
> (브라우저 목업에서도 시즌이 돌아야 하므로). 기준점·주기를 바꿀 때는 **양쪽을 함께**
> 고칠 것 — 한쪽만 바꾸면 웹이 보는 시즌과 기록되는 시즌이 어긋난다.
