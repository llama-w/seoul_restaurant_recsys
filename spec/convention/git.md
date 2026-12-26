# Git 규약 (Git Flow)

## 브랜치
| 브랜치 | 역할 | 분기 → 병합 |
|---|---|---|
| `main` | 배포 가능한 안정 버전. 릴리스마다 태그(`v0.1.0`) | |
| `develop` | 다음 릴리스를 위한 통합 브랜치 | |
| `feature/<서비스>-<내용>` | 기능 개발 (예: `feature/place-bbox-search`) | `develop` → `develop` |
| `release/<버전>` | 릴리스 준비(버전, 문서, 버그 수정만) | `develop` → `main` + `develop` |
| `hotfix/<내용>` | `main`의 긴급 수정 | `main` → `main` + `develop` |

- `main`, `develop`에는 직접 커밋하지 않고 PR로만 합친다 (init 커밋은 예외).
- feature는 `--no-ff` 병합(또는 GitHub의 Create a merge commit)으로 브랜치 이력을 남긴다.
- 1주일 MVP 특성상 release 브랜치는 7일차 마무리 때 한 번만 쓴다.

## 커밋 메시지 (Conventional Commits)
`<type>(<scope>): <요약>`. 요약은 짧게, 명령형.

| type | 용도 |
|---|---|
| `feat` | 기능 추가 |
| `fix` | 버그 수정 |
| `docs` | 문서만 변경 |
| `refactor` | 동작 변화 없는 구조 개선 |
| `test` | 테스트 추가/수정 |
| `chore` | 빌드 설정, 의존성, 폴더 정리 등 코드 동작과 무관한 잡무 |

- scope: `auth`, `place`, `rc`, `gateway`, `contracts`, `infra`, `data`, `spec`
- 예: `feat(place): add bbox restaurant query`, `chore(infra): add postgis init script`
- 서비스를 가로지르는 변경은 `contracts/`를 먼저 커밋한다.

## 커밋하지 않는 것
`.env*`(값이 빈 견본 `.env.example`, `.env.prod.example` 제외), `.venv/`, `build/`, `.gradle/`, `.idea/`, `.DS_Store`, 대용량 원본 데이터(`data/raw/`)
