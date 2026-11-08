# 팀원 구성

누가 어떤 CLI와 모델로 도는지 기록하는 **단일 출처**. `scripts/spawn.sh`가 아래 표를 읽어 패널을 만든다.
모델이나 CLI를 바꾸면 이 표를 고치고 `CHANGELOG.md`에 이유를 남긴다.

## 구성

| 역할 | CLI | 모델 | 탭 | 비고 |
|---|---|---|---|---|
| lead | claude | opus | team_leader | 메인 세션. spawn 대상 아님 (모델은 세션의 `/model`로 정함) |
| planner | claude | sonnet | team_leader | |
| developer | claude | sonnet | dev_team | |
| tester | claude | sonnet | dev_team | |

- **역할**: `roles/<역할>.md`와 herdr 에이전트 이름이 같다.
- **CLI**: herdr `agent start --kind` 값. 지금은 `claude`, `codex`를 지원한다.
  - `claude`: `claude --agent <역할> --model <모델>`로 띄운다. 역할 정의는 `.claude/agents/<역할>.md`(= `roles/` 링크)에서 읽힌다.
  - `codex`: `codex -m <모델>`로 띄운 뒤 첫 프롬프트로 `roles/<역할>.md`를 읽고 그 역할을 따르라고 보낸다 (codex는 `--agent`가 없다).
- **모델**: CLI에 넘기는 값 그대로 쓴다 (claude는 `opus`/`sonnet`/`haiku` 같은 별칭 또는 전체 모델 ID, codex는 OpenAI 모델 이름).
- **탭**: herdr 탭 이름. 같은 탭의 팀원은 표의 행 순서대로 왼쪽부터 나란히 놓인다. 팀장이 있는 탭은 팀장이 맨 왼쪽.

```
탭 team_leader                       탭 dev_team
┌────────────────┬────────────────┐  ┌────────────────┬────────────────┐
│ lead (팀장)    │ planner        │  │ developer      │ tester         │
└────────────────┴────────────────┘  └────────────────┴────────────────┘
```

- 기획(사용자 ↔ 팀장 ↔ 기획자)과 구현(개발자 ⇄ 테스터, `cycle.sh`)을 탭으로 나눈다. 사용자는 팀장 탭만 보면 되고, 구현 진행은 필요할 때 `dev_team` 탭에서 본다.
- 병렬 쌍을 추가하면 쌍마다 탭을 하나 더 둔다 (예: `dev_team_rc`).

## 모델 선택 기준
- 팀장: 판단(스펙 판정, 결함 재분류, 병합)이 많아 가장 능력 있는 모델
- 기획자, 개발자, 테스터: 범위가 정해진 작업이라 중간 모델. 판단이 많이 필요한 태스크가 생기면 그때 올린다
- 같은 역할에 다른 CLI/모델을 비교해 보고 싶으면 역할을 하나 더 만들고(예: `tester-codex`) 행을 추가한다
