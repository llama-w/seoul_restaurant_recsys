# 팀원 구성

누가 어떤 CLI와 모델로 도는지 기록하는 **단일 출처**. `scripts/spawn.sh`가 아래 표를 읽어 패널을 만든다.
모델이나 CLI를 바꾸면 이 표를 고치고 `CHANGELOG.md`에 이유를 남긴다.

## 구성

| 역할 | CLI | 모델 | 위치 | 비고 |
|---|---|---|---|---|
| lead | claude | opus | left | 메인 세션. spawn 대상 아님 (모델은 세션의 `/model`로 정함) |
| planner | claude | sonnet | right-1 | |
| developer | claude | sonnet | right-2 | |
| tester | claude | sonnet | right-3 | |

- **역할**: `roles/<역할>.md`와 herdr 에이전트 이름이 같다.
- **CLI**: herdr `agent start --kind` 값. 지금은 `claude`, `codex`를 지원한다.
  - `claude`: `claude --agent <역할> --model <모델>`로 띄운다. 역할 정의는 `.claude/agents/<역할>.md`(= `roles/` 링크)에서 읽힌다.
  - `codex`: `codex -m <모델>`로 띄운 뒤 첫 프롬프트로 `roles/<역할>.md`를 읽고 그 역할을 따르라고 보낸다 (codex는 `--agent`가 없다).
- **모델**: CLI에 넘기는 값 그대로 쓴다 (claude는 `opus`/`sonnet`/`haiku` 같은 별칭 또는 전체 모델 ID, codex는 OpenAI 모델 이름).
- **위치**: 탭 1 안의 자리. 팀장이 왼쪽 전체, 팀원은 오른쪽에 위에서부터 `right-1`, `right-2`, `right-3` 순서로 쌓는다 (같은 높이).

```
┌──────────────┬──────────────┐
│              │ right-1      │
│              ├──────────────┤
│ left (lead)  │ right-2      │
│              ├──────────────┤
│              │ right-3      │
└──────────────┴──────────────┘
```

## 모델 선택 기준
- 팀장: 판단(스펙 판정, 결함 재분류, 병합)이 많아 가장 능력 있는 모델
- 기획자, 개발자, 테스터: 범위가 정해진 작업이라 중간 모델. 판단이 많이 필요한 태스크가 생기면 그때 올린다
- 같은 역할에 다른 CLI/모델을 비교해 보고 싶으면 역할을 하나 더 만들고(예: `tester-codex`) 행을 추가한다
