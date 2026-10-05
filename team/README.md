# team

팀장/개발자/테스터 에이전트 정의와 운영 도구. 이 폴더만 떼어 별도 저장소로 분리할 수 있게 프로젝트 고유 내용을 넣지 않는다.
프로젝트 고유 규칙은 각 프로젝트의 `CLAUDE.md`와 `spec/`을 읽게 하는 방식으로 연결한다.

```
team/
  roles/       역할 정의 (단일 출처). .claude/agents/ 는 여기를 가리키는 심볼릭 링크
  scripts/     spawn.sh (패널 생성), dispatch.sh (일 시키고 결과 받기)
  workflow.md  순환 규칙
  CHANGELOG.md 역할/워크플로 변경 이력
```

## 사용
```bash
team/scripts/spawn.sh                                  # 오른쪽 위 developer, 아래 tester 패널 생성
team/scripts/dispatch.sh developer "<브리프>"
team/scripts/dispatch.sh tester "<검증 요청>"
```

## 개선 방법
역할 파일을 고치면 `CHANGELOG.md`에 무엇을 왜 바꿨는지 한 줄 남긴다 (예: 테스터가 놓친 결함 유형이 있으면 점검 항목 추가).
분리 시: `git subtree split --prefix=team -b team-only` 로 이력을 보존해 새 저장소로 옮긴다.
