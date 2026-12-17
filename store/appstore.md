# App Store Connect 등록정보

> App Store Connect → 앱 → (iOS 앱) 1.0 버전 준비 / 앱 정보 / 앱 개인정보 에 붙여 넣는다.
> 설명(4000자)은 `listing-ko.md` · `listing-en.md`의 "자세한 설명"을 그대로 쓴다 (App Store 제한도 4000자).
> 글자 수 제한: 이름 30 · 부제 30 · 프로모션 텍스트 170 · 키워드 100 (쉼표 포함, 띄어쓰기 없이).
> 출시 후(iOS 2026-12-11 출시, 2026-12-17 App Store 버전 1.0.1)에는 "버전 정보" 칸(마케팅 URL 등)을 **새 버전을 제출할 때만** 바꿀 수 있다(추정). 아래 "다음 iOS 버전 제출 체크리스트"를 따른다.

## 기본 정보 (앱 정보)

| 항목 | 값 |
|---|---|
| 번들 ID | `com.bounce.tower` |
| SKU | `bounce-tower-ios` |
| 기본 언어 | 영어(미국) — 한국어는 현지화로 추가 |
| 기본 카테고리 / 보조 | 게임 → 아케이드 / 게임 → 캐주얼 |
| 가격 | 무료 |
| 개인정보처리방침 URL | https://dev-hojung.github.io/bounce_tower/privacy |
| 지원 URL | https://dev-hojung.github.io/bounce_tower/privacy (지원 전용 페이지가 생기면 교체) |
| 마케팅 URL | https://dev-hojung.github.io/ — AdMob iOS app-ads.txt 인증 기준(#441·#442). **영어(미국)·한국어 현지화 모두** 입력. 루트가 200을 반환하는지 확인한 뒤(#339, 2026-12-17 현재 404) 다음 버전 제출 때 반영. 끝에 `/`를 붙이고 경로는 붙이지 않음. 현재 출시본(1.0.1)의 Developer Website(`sellerUrl`)는 `https://dev-hojung.github.io/bounce_tower/privacy`로 호스트는 이미 맞음(2026-12-17 측정, 아래 표) |
| 저작권 | `2026 HoJung Kim` |

## 한국어

**이름**
```
바운스 타워
```

**부제** (30자)
```
타워를 돌려 빈틈으로 떨어뜨려라
```

**프로모션 텍스트** (170자, 심사 없이 수시 변경 가능)
```
드래그 한 번이면 규칙 끝! 5콤보를 넘기면 공이 불타오르는 RAGE 모드로 링을 부수며 내려가요. 2주마다 새로 시작하는 시즌 랭킹에서 한정 스킨을 노려 보세요.
```

**키워드** (100자)
```
공,낙하,나선,원터치,아케이드,캐주얼,오프라인,하이퍼캐주얼,킬링타임,콤보,랭킹,중독,튕기기,네온,부수기
```

## English (U.S.)

**Name**
```
Bounce Tower
```

**Subtitle** (30)
```
Spin the tower, drop the ball
```

**Promotional text** (170)
```
One drag and you know the rules. Chain five drops to ignite RAGE mode and smash straight through the rings. New two-week season every fortnight — chase the limited skin.
```

**Keywords** (100)
```
ball,drop,spiral,arcade,casual,offline,one touch,hyper casual,tap,combo,fall,smash,neon,endless
```

## 스크린샷

`store/screenshots-ios/` (재생성: `tool/store/ios-shots.sh`)

| 기기 칸 | 크기 | 폴더 |
|---|---|---|
| iPhone 6.9" 디스플레이 | 1320×2868 | `iphone-6.9/ko`, `iphone-6.9/en` |
| iPad 13" 디스플레이 | 2064×2752 | `ipad-13/ko`, `ipad-13/en` |

- 6.9"와 13"만 올리면 더 작은 기기 칸은 자동으로 줄여서 씁니다.
- 순서: 01 홈 → 02 플레이 → 03 RAGE → 04 랭킹 → 05 상점 → 06 출석.
- 한국어 현지화에는 `ko`, 영어(미국)에는 `en` 폴더를 올립니다.

## 앱 개인정보 (데이터 수집 라벨)

"데이터를 수집합니다"를 선택하고 아래를 입력한다. (코드 기준: AdMob, Firebase Analytics·Crashlytics·익명 Auth·Firestore 랭킹)

| 데이터 유형 | 용도 | 사용자와 연결 | 추적에 사용 |
|---|---|---|---|
| 식별자 → 기기 ID (광고 식별자 IDFA) | 제3자 광고 | 아니요 | **예** (ATT 동의한 경우만) |
| 식별자 → 사용자 ID (익명 Firebase UID) | 앱 기능 (랭킹·진행도 백업) | 예 | 아니요 |
| 사용자 콘텐츠 → 기타 (닉네임, 점수) | 앱 기능 (랭킹) | 예 | 아니요 |
| 사용 데이터 → 제품 상호작용 | 분석 | 아니요 | 아니요 |
| 사용 데이터 → 광고 데이터 | 제3자 광고 | 아니요 | 예 |
| 진단 → 충돌 데이터 | 앱 기능 (오류 수정) | 아니요 | 아니요 |

- 계정 연결(Google/Apple 로그인)은 첫 출시에서 꺼져 있으므로 이메일·이름은 수집하지 않음.
- 이 표는 코드에서 추정한 것이다. AdMob·Firebase의 공식 "App Store 개인정보 라벨" 안내와 대조해 최종 확인할 것.

## 연령 등급

- 폭력·선정성·도박 등 모든 항목 "없음" → 4+ 예상
- "제한 없는 웹 접근": 아니요 (게임은 앱 안 로컬 HTML)
- 광고 포함: 예

## 다음 iOS 버전 제출 체크리스트 (#442)

AdMob은 App Store의 Developer Website(마케팅 URL) **호스트**에서 `/app-ads.txt`를 찾는다 ([AdMob 도움말](https://support.google.com/admob/answer/9363762)).

**측정 기록** (iTunes lookup `https://itunes.apple.com/lookup?bundleId=<ID>&country=<cc>`)

| 측정일 | 조회 번들 ID | country | resultCount | sellerUrl | 판정 |
|---|---|---|---|---|---|
| 2026-12-17 | com.bounce.tower | us | 1 | `https://dev-hojung.github.io/bounce_tower/privacy` | ① 아님 (호스트 일치) |
| 2026-12-17 | com.bounce.tower | kr | 1 | `https://dev-hojung.github.io/bounce_tower/privacy` | ① 아님 (호스트 일치) |
| 2026-12-17 | com.bouncetower.bounceTower | us | 0 | (결과 없음) | 해당 번들 없음 |
| 2026-12-17 | com.bouncetower.bounceTower | kr | 0 | (결과 없음) | 해당 번들 없음 |

- 실제 App Store 번들 ID는 `com.bounce.tower`(trackId 6840293587, 버전 1.0.1, 2026-12-16T16:50:14Z 출시)이다. `출시_체크리스트.md`의 `com.bouncetower.bounceTower` 기록은 낡은 값이다.
- 같은 날 `https://dev-hojung.github.io/app-ads.txt`는 200 `text/plain`, 루트 `https://dev-hojung.github.io/`는 404였다.

**제출 전후 할 일 (대표 작업)**

- [ ] 1. **AdMob 상태 확인**: AdMob → 앱 → Bounce Tower (iOS) → app-ads.txt 탭의 상태(확인됨/불일치/미확인)와, 표시된 스니펫이 `https://dev-hojung.github.io/app-ads.txt`의 줄과 글자 하나까지 같은지 확인한다.
- [ ] 2. **앱 연결 확인**: AdMob의 Bounce Tower iOS 앱이 App Store「바운스타워」(id6840293587, `com.bounce.tower`) 항목에 연결돼 있는지 확인한다.
- [ ] 3. **루트 404 해소(#339)**: `dev-hojung.github.io` 저장소에 `index.html`과 `.nojekyll`을 올리고 루트가 200인지 확인한다. Plain Focus(#441)와 같은 작업이라 한 번만 하면 된다.
- [ ] 4. **마케팅 URL 입력**: 다음 iOS 버전(현재 출시 1.0.1보다 높은 번호)을 만들 때 영어(미국)·한국어 버전 정보의 마케팅 URL에 `https://dev-hojung.github.io/`를 넣고 제출한다. 루트가 200이 아니면 넣지 않고 지금 값을 유지한다(외부 반영, 대표 승인).
- [ ] 5. **반영 확인**: 승인 뒤 App Store 앱 페이지에 "Developer Website"가 보이는지 확인하고, 위 lookup을 다시 돌려 `sellerUrl`이 `https://dev-hojung.github.io/`로 바뀌었는지 기록한다(개발 요청 가능).
- [ ] 6. **업데이트 확인**: AdMob app-ads.txt 탭에서 "업데이트 확인"을 누르고 24시간 뒤 상태를 기록한다.

**이용약관·방침 링크 (#454, 대표 작업)**

- [ ] 7. **웹 약관 게시 먼저**: app-policies `bounce-tower/terms/`를 게시(= 시행)한 뒤 앱 빌드를 제출한다. 반대로 하면 계정 창의 "Terms of use"가 404를 연다. 게시일이 2026-12-17과 다르면 페이지 날짜 4곳(EN·KO 각 2곳)을 고친다.
- [ ] 8. **앱 안 링크 확인**: 이번 버전부터 계정 창(랭킹 → 계정 관리)에 "Privacy policy · Terms of use / 개인정보처리방침 · 이용약관"이 있다(`lib/main.dart` `policyUrls`, App Review 5.1.1(i) 앱 안 방침 링크). 실기기에서 두 링크가 시스템 브라우저로 열리는지 확인한다.
- [ ] 9. **EULA 설정**: App Store Connect → 앱 정보 → 사용권 계약(License Agreement)이 Apple 표준 EULA인지 확인한다. 권장은 표준 유지(웹 약관 12항이 표준 EULA 병행 적용을 안내). 맞춤 EULA라면 원문을 개발에 전달해 웹 약관과 충돌 여부를 대조한다.
- [ ] 10. **약관 URL(선택)**: 앱 설명 끝에 `Terms of Use: https://dev-hojung.github.io/app-policies/bounce-tower/terms/`를 넣을지 정한다.
- [ ] 11. **방침·지원 URL 통일 여부**: 위 기본 정보의 방침·지원 URL(옛 주소 `dev-hojung.github.io/bounce_tower/privacy`)을 앱 안 링크와 같은 `https://dev-hojung.github.io/app-policies/bounce-tower/privacy/`로 바꿀지 정한다. 바꾸면 마케팅 URL(4번)과 호스트는 같으므로 app-ads.txt 판정에는 영향이 없다(추정).

## 심사 메모 (App Review Information)

```
Bounce Tower is an offline arcade game. No login is required; an anonymous account is created
automatically for rankings and progress backup, and can be deleted in-app (Ranking → Manage account → Delete account).
Ads are served by Google AdMob. The App Tracking Transparency prompt is shown at app launch.
```

- 로그인 정보: 필요 없음 (데모 계정 칸 비움)
- 연락처: 대표 이름·전화·이메일 직접 입력
