# team

에이전트 팀(팀장, 기획자, 개발자, 테스터) 운영 기록.

**실행 설정은 이 저장소가 아니라 전역 키트가 단일 출처다.** 역할 정의(`~/.claude/agents/*.md`), 팀원 구성표(`~/.claude/team/members.md`), 스크립트(`~/.claude/team/scripts/`)는 Obsidian 볼트의 `agent-team-kit`에서 `install.sh`로 설치하고, 고치면 `export.sh`로 키트에 되돌린다. 여러 PC(개인 맥, 회사 Windows)와 여러 프로젝트에서 같은 팀을 쓰기 위해서다.

이 폴더에는 이 프로젝트에서 팀 방식을 만들고 고쳐 온 기록만 남긴다.

- [workflow.md](workflow.md): 이 프로젝트에서 정한 순환 규칙 (기획, 구현, 작업 폴더)
- [CHANGELOG.md](CHANGELOG.md): 0.1.0 ~ 0.7.0 변경 이력 (이후 이력은 키트의 `team/CHANGELOG.md`)

## 프로젝트에서 쓰는 법

```bash
# herdr 안, 이 저장소 메인 폴더에서 팀장(claude, opus) 실행 후
bash ~/.claude/team/scripts/spawn.sh                 # team-leader: 팀장+기획자 / dev-team: 개발자+테스터
bash ~/.claude/team/scripts/dispatch.sh planner "<기획 과제>"
bash ~/.claude/team/scripts/cycle.sh <스펙> <브리프> <작업 폴더>   # 0 PASS, 2 MAX_ROUNDS, 3 SPEC_ISSUE, 4 DEV_ESCALATION
```

프로젝트 고유 규칙(SDD, TDD, 헥사고날, Git Flow 등)은 루트 `CLAUDE.md`에 있고 팀원들이 그것을 읽는다.
