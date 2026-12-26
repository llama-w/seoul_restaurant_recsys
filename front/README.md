# Tastile iOS 앱 (front)

SwiftUI 앱. 스펙: [front-ios-mvp](../spec/features/front-ios-mvp.md)에서 시작해 `spec/features/front-*.md`로 이어진다 (화면 재디자인, 일기장 [front-visit-diary](../spec/features/front-visit-diary.md), 맛집 리스트 홈 [front-list-first](../spec/features/front-list-first.md), 업종 타일·서울 정복판·지도 탭 [front-trip-look](../spec/features/front-trip-look.md), 동 확대 [front-conquest-dong](../spec/features/front-conquest-dong.md)). 백엔드는 로컬 gateway(`http://localhost:9000`)를 쓴다.

## 준비물 (한 번)
1. Xcode 설치. `xcode-select`가 Command Line Tools면 명령 앞에 `export DEVELOPER_DIR=/Applications/Xcode-<버전>.app/Contents/Developer`를 붙인다 (`scripts/test.sh`는 비어 있으면 `Xcode-27.1.0.app`을 기본으로 쓴다)
2. `brew install xcodegen`
3. NCP 콘솔 Maps 애플리케이션(Dynamic Map)에 iOS Bundle ID `com.llamaw.tastile` 등록 (지도 탭, 2026-12-26 front-trip-look.md로 되살림)
4. 네이버 지도 키: `cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig` 후 `NAVER_MAP_CLIENT_ID`에 Client ID를 넣는다 (`.env.dev`의 `NAVER_MAP_CLIENT_ID`와 같은 값). `Secrets.xcconfig`는 gitignore. Client Secret은 앱에 넣지 않는다. 키가 없어도 빌드·테스트는 된다

## 명령
```bash
cd front
xcodegen generate                          # project.yml -> Tastile.xcodeproj (생성물, 커밋 안 함)
cd Packages/TastileCore && swift test      # Core 단위 테스트 (시뮬레이터 불필요)
sh scripts/test.sh                         # import 검사 + xcodegen + Core swift test + 앱 xcodebuild test
```
`scripts/test.sh` 환경 변수: `SIM_NAME`(기본 `iPhone 17 Pro`), `SIM_OS`(기본 `26.4`), `DEVELOPER_DIR`.

CI는 없다. PR 전에 로컬에서 `scripts/test.sh`를 돌리고 결과를 PR 본문에 붙인다.

## 구조
- `Packages/TastileCore`: Foundation(+Observation, CryptoKit)만 import하는 로컬 SPM 패키지. 순수 함수, API 클라이언트, 상태 모델, 포트
- `Tastile/`: 앱 타깃 (어댑터 + 화면). `Config/`: xcconfig. 네이버 지도 SDK는 SPM `SPM-NMapsMap` 3.24.1 고정. 오픈소스 고지는 `THIRD_PARTY_NOTICES.md`
