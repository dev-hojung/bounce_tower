# App Store Connect 등록정보

> App Store Connect → 앱 → (iOS 앱) 1.0 버전 준비 / 앱 정보 / 앱 개인정보 에 붙여 넣는다.
> 설명(4000자)은 `listing-ko.md` · `listing-en.md`의 "자세한 설명"을 그대로 쓴다 (App Store 제한도 4000자).
> 글자 수 제한: 이름 30 · 부제 30 · 프로모션 텍스트 170 · 키워드 100 (쉼표 포함, 띄어쓰기 없이).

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
| 저작권 | `2026 HoJung Kim` |

## 한국어

**이름**
```
바운스 타워 : Bounce Tower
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
헬릭스,점프,공,낙하,원터치,아케이드,캐주얼,오프라인,타워,하이퍼캐주얼,킬링타임,무료게임,콤보,랭킹,중독
```

## English (U.S.)

**Name**
```
Bounce Tower: Helix Drop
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
helix,jump,ball,drop,stack,spiral,arcade,casual,offline,one touch,hyper casual,tap,combo,fall,smash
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

## 심사 메모 (App Review Information)

```
Bounce Tower is an offline arcade game. No login is required; an anonymous account is created
automatically for rankings and progress backup, and can be deleted in-app (Ranking → Manage account → Delete account).
Ads are served by Google AdMob. The App Tracking Transparency prompt is shown at app launch.
```

- 로그인 정보: 필요 없음 (데모 계정 칸 비움)
- 연락처: 대표 이름·전화·이메일 직접 입력
