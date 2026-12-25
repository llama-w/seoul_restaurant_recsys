# team

에이전트 팀(팀장, 개발자, QA) 운영 기록.

**실행 설정은 이 저장소가 아니라 전역 설정이 단일 출처다.** 역할 정의(`~/.claude/agents/*.md`)와 팀원 구성표(`~/.claude/team/members.md`)는 `~/.claude`에 있다. 원본은 `github.com/llama-w/claude-agent` 저장소이고 `install.sh`로 설치한다. 여러 PC와 여러 프로젝트에서 같은 팀을 쓰기 위해서다.

이 폴더에는 이 프로젝트에서 팀 방식을 만들고 고쳐 온 기록만 남긴다.

- [workflow.md](workflow.md): 옛 방식(herdr, 기획자, `cycle.sh`)의 순환 규칙 기록. 지금은 쓰지 않는다.
- [CHANGELOG.md](CHANGELOG.md): 0.1.0 ~ 1.0.0 변경 이력 (이후 이력은 `~/.claude/team/CHANGELOG.md`)

## 프로젝트에서 쓰는 법

```bash
# 이 저장소 메인 폴더에서 팀장(chief)으로 세션을 연다
/chief                # 또는: claude --agent chief
```

팀장이 같은 세션 안에서 개발자(dev)와 QA(qa)를 서브에이전트로 부른다. 기획자는 없다. 스펙은 팀장이 사용자와 이야기하며 쓴다.

일의 크기에 따라 흐름이 다르다.

- 작은 일(동작이 안 바뀜, 설정값 하나 변경): 개발자가 스펙 없이 고친다. 팀장이 diff와 테스트를 확인한다.
- 보통 일(동작이 바뀜): 팀장이 스펙을 쓰고 사용자가 승인한다. 개발자가 구현하고 QA가 검증한다. 애매하면 보통으로 본다.

프로젝트 고유 규칙(SDD, TDD, 헥사고날, Git Flow 등)은 루트 `CLAUDE.md`에 있고 팀원들이 그것을 읽는다.
