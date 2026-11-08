# team

에이전트 팀(팀장, 기획자, 개발자, 테스터)의 역할 정의와 운영 도구.
이 폴더만 떼어 별도 저장소로 분리할 수 있게 프로젝트 고유 내용은 넣지 않는다. 프로젝트 규칙은 각 프로젝트의 `CLAUDE.md`와 `spec/`을 읽게 해서 연결한다.

## 구성

```
team/
  roles/        역할 정의 (단일 출처). .claude/agents/<역할>.md 는 여기를 가리키는 심볼릭 링크
    lead.md       팀장
    planner.md    기획자
    developer.md  개발자
    tester.md     테스터
  scripts/
    spawn.sh      members.md를 읽어 탭과 팀원 패널 생성 (이미 떠 있으면 건너뜀)
    dispatch.sh   역할 에이전트에게 일 시키고 결과 받기
    cycle.sh      개발자 ⇄ 테스터 왕복을 돌리고 최종 결과만 반환
  members.md    팀원별 CLI·모델·탭 (단일 출처, spawn.sh가 읽음)
  workflow.md   순환 규칙 (상세)
  CHANGELOG.md  역할/워크플로 변경 이력
```

## 역할

| 역할 | 실행 위치 | 하는 일 | 할 수 있는 것 | 하지 않는 것 |
|---|---|---|---|---|
| 팀장 (`lead`) | 메인 세션 | 사용자 창구, 기획 의뢰·검토, 태스크 분배, 판정, 병합 | 스펙/계약 수정, 커밋, push, PR | 구현 코드 작성 |
| 기획자 (`planner`) | `team_leader` 탭 오른쪽 | 팀장이 맡긴 스펙 초안, 일정/우선순위 제안, 문서 간 충돌 지적 | `spec/features/` 파일 작성 | 코드·테스트·계약 수정, 커밋 |
| 개발자 (`developer`) | `dev_team` 탭 왼쪽 | 승인된 스펙의 태스크를 TDD로 구현 | 작업 브랜치에 커밋 | 스펙 변경, push, 병합, 하위 에이전트 |
| 테스터 (`tester`) | `dev_team` 탭 오른쪽 | 인수 조건 기준 검증, 경계 입력 시도, 규약 점검 | 테스트·린트 실행, 확인용 스크립트(스크래치패드) | 프로덕션 코드 수정, 커밋 |

팀원별 CLI(claude/codex)와 모델은 [members.md](members.md)에 기록한다. 지금은 팀장 Opus, 나머지 Sonnet이고 모두 Claude Code다.
역할 파일 frontmatter의 `model`은 같은 역할을 Claude Code 하위 에이전트(Agent 도구)로 부를 때 쓰이고, herdr 패널은 `members.md`의 모델로 띄운다.

## 화면 배치 (herdr 탭 두 개)

```
탭 team_leader                       탭 dev_team
┌────────────────┬────────────────┐  ┌────────────────┬────────────────┐
│ 팀장 (메인)    │ planner        │  │ developer      │ tester         │
└────────────────┴────────────────┘  └────────────────┴────────────────┘
```

기획은 `team_leader`, 구현 순환은 `dev_team`. 사용자는 `team_leader` 탭만 보면 된다. 탭과 순서는 [members.md](members.md)의 `탭` 열로 바꾼다.

## 작업 폴더 (요약, 상세는 [workflow.md](workflow.md))
- 사용자와 팀장은 항상 메인 폴더. 기본 쌍(개발자 + 테스터)도 메인 폴더의 작업 브랜치에서 일한다.
- 병렬이 필요할 때만 추가 쌍을 워크트리(`../<저장소>-wt-<이름>`)에서 돌리고, 병합 후 정리한다.

## 순환 (요약, 상세는 [workflow.md](workflow.md))

```
사용자 ──요청──▶ 팀장 ──기획 과제──▶ 기획자: 초안
                    ▲                       │
                    └──────── 검토 ◀─────────┘
팀장 ──정리본(핵심 결정, 승인 항목)──▶ 사용자: 승인
                                        │
         ┌──────────────────────────────┘
         ▼
팀장 ──브리프──▶ cycle.sh ┌─────────────────────────────────────┐
                          │ 개발자: TDD 구현, 커밋              │
                          │    ▼                                │
                          │ 테스터: PASS / FAIL / SPEC_ISSUE    │
                          │    │ FAIL                           │
                          │    ▼                                │
                          │ 개발자: 수정 ──▶ 테스터: 재검증     │
                          │ (최대 3회)                          │
                          └──────────────┬──────────────────────┘
                                         ▼
팀장 ◀── 최종 결과 하나: PASS / MAX_ROUNDS / SPEC_ISSUE / DEV_ESCALATION
  │
  └─ PASS면 Minor 재판정 후 push + PR
```

사용자는 **팀장에게만** 요청한다. 사용자 승인이 필요한 곳은 **스펙과 계획**뿐이다. 구현, push, PR, 병합은 팀장이 묻지 않고 진행한다.

## 사용법

```bash
# 팀원 패널 생성 (herdr 안, 팀장 패널에서). members.md의 CLI·모델·위치대로 띄우고, 이미 떠 있는 팀원은 건너뛴다
team/scripts/spawn.sh

# 태스크 하나를 개발자 ⇄ 테스터 순환으로 끝까지 (기본 경로)
team/scripts/cycle.sh spec/features/<기능>.md <브리프.md> <작업 폴더>
echo $?   # 0 PASS, 2 MAX_ROUNDS, 3 SPEC_ISSUE, 4 DEV_ESCALATION

# 한 역할에게 단발로 일 시키기: 끝날 때까지 기다린 뒤 마지막 출력을 보여준다
team/scripts/dispatch.sh planner "<기획 과제>"
team/scripts/dispatch.sh tester "<단발 검증 요청>"

# 상태 확인
herdr agent list
herdr agent read <역할>
```

## 브리프와 리포트 규약

**개발자 브리프**에 넣는 것: 스펙 경로, 대상 인수 조건, 작업 브랜치와 `BASE` 커밋, 건드릴 파일 범위, 이전 태스크의 인터페이스, 리포트 파일 경로. 지난 대화 요약은 넣지 않는다.

**테스터 요청**에 넣는 것: 스펙 경로, `BASE..HEAD` 커밋 범위, 개발자 리포트 경로, 특히 볼 위험(통계 테스트 안정성, 경계 입력, 성능 기준).

**리포트**는 `cycle.sh`의 작업 폴더에 파일로 쌓인다 (`dev-report.md`, `test-round-<N>.md`, `cycle.log`). 응답에는 한 줄 요약만 담는다. 스크립트는 화면 출력이 아니라 파일의 아래 줄로 다음 단계를 정한다.
- 개발자: 리포트 마지막 줄 `STATUS: DONE | DONE_WITH_CONCERNS | NEEDS_CONTEXT | BLOCKED`
- 테스터: 보고서 첫 줄 `VERDICT: PASS | FAIL | SPEC_ISSUE` + 결함 목록 (Critical / Important / Minor)

Minor 결함은 수정 순환에 넣지 않고 PR 설명에 남긴다.

## 운영하며 배운 것

| 상황 | 원인 | 대응 |
|---|---|---|
| 개발자가 `__pycache__/*.pyc`를 커밋 | `.gitignore` 누락, 개발자 자체 점검이 "우려 없음" | 테스터가 직접 재실행해서 잡음. `developer.md`에 산출물 커밋 금지 규칙 추가 (0.1.1) |
| 여러 에이전트가 같은 작업 폴더를 씀 | herdr 패널이 모두 같은 저장소 경로에서 실행됨 | 개발자는 `git add <파일>`만 쓰고 `git add -A` 금지. 에이전트가 일하는 중에는 팀장이 브랜치를 바꾸지 않는다. 동시에 다른 브랜치가 필요하면 `git worktree`를 쓴다 |
| PR이 CI를 통과했는데 병합되지 않음 (`BEHIND`) | 앞선 PR이 병합돼서 브랜치가 `develop`보다 뒤처짐 | `gh pr update-branch <번호>`로 갱신하면 CI 재실행 후 자동 병합 |
| 세션이 끊겨 개발자 리포트가 사라짐 | 리포트를 세션 스크래치패드에 둠 | 커밋은 git에 남으므로 커밋 범위로 테스터 검증을 다시 돌린다. 리포트가 없다고 검증을 건너뛰지 않는다 |
| QA 결과가 매번 팀장을 거쳐 왕복이 느림 | 처음 설계가 "문제가 있으면 팀장에게 보고"라 FAIL마다 팀장이 중계. 실제로는 판정할 것 없이 전달만 한 경우가 대부분 | `cycle.sh`로 개발자 ⇄ 테스터 직접 왕복, 팀장은 최종 결과만 받음 (0.3.0). 스펙 문제와 3회 초과는 여전히 팀장에게 올라온다 |
| 테스터가 스펙 위반을 Minor로 분류 | tz 처리(스펙은 UTC)를 Minor로 판정 | 테스터는 스펙 불일치를 명시하고, 팀장이 PASS 때도 Minor 목록을 재판정 |
| 승인 여부가 애매함 | "진행해 줘" 같은 요청을 스펙 승인으로 해석 | 스펙 승인은 승인 항목을 명시해서 따로 받는다 |

## 재시작과 복구

1. `git status`로 커밋 안 된 변경이 없는지, 각 에이전트가 `idle`인지(`herdr agent list`) 확인한 뒤 재시작한다.
2. 재시작하면 에이전트의 대화 기억은 사라진다. 필요한 맥락은 스펙, 커밋, 브리프로 다시 준다.
3. 에이전트 이름(`developer`, `tester`, `planner`)이 목록에 없으면 위 사용법으로 다시 띄운다.
4. 진행 상황은 git 브랜치와 PR 목록(`gh pr list --state all`)을 기준으로 복원한다.

## 개선 방법

- 역할 파일을 고치면 `CHANGELOG.md`에 무엇을 왜 바꿨는지 한 줄 남긴다. 결함을 놓친 유형이 있으면 테스터 점검 항목에 추가하는 식으로 키운다.
- 반복되는 절차가 역할 파일을 비대하게 만들면 스킬(`.claude/skills/<이름>/SKILL.md`)로 뺀다.
- 범용으로 쓰려면 `agents/`와 `skills/`를 묶어 Claude Code 플러그인으로 만든다.
- 별도 저장소로 분리: `git subtree split --prefix=team -b team-only`로 이력을 보존해서 옮긴다.
