# Changelog

## 0.3.0
순환 구조 변경: 팀장 중계 → 개발자 ⇄ 테스터 직접 왕복 (`cycle.sh`)

- 문제: 처음 설계는 테스터 결과를 매번 팀장이 받아 판정한 뒤 개발자에게 다시 넘기는 구조였다. 실제로 돌려 보니
  (pyc 커밋, tz 처리, import 검사) 결함이 명확해서 팀장은 판정 없이 전달만 했고, 왕복마다 팀장이 끼어 느리고
  팀장 컨텍스트에 매 라운드 출력이 쌓였다. 사용자가 원래 의도한 흐름(개발자 ⇄ QA가 끝낸 뒤 팀장에게 보고)과도 달랐다.
- 고려한 대안: 에이전트가 서로 `dispatch.sh`로 직접 호출. 개발자가 테스터 응답을 기다리는 동안 테스터가 개발자를
  호출하면 서로 기다리다 멈출 수 있어 버렸다.
- 변경
  - `scripts/cycle.sh` 추가: 개발자 → 테스터 → (FAIL) 개발자 수정 → 테스터 재검증을 최대 3회 돌리고 최종 결과 하나만 반환
    (종료 코드 0 PASS, 2 MAX_ROUNDS, 3 SPEC_ISSUE, 4 DEV_ESCALATION)
  - 단계 판정은 화면 출력이 아니라 리포트 파일의 `STATUS:` / `VERDICT:` 줄로 한다
  - tester: `SPEC_ISSUE` 판정 추가 (스펙 문제는 개발자에게 보내지 않고 팀장에게 올림), 스펙 불일치는 Minor여도 명시
  - developer: 수정 요청 때 Critical/Important만 고침, 스펙 때문에 못 고치면 `BLOCKED`
  - lead: 최종 결과별 대응 규칙, PASS 때도 Minor 재판정 (tz 건처럼 Minor로 분류된 스펙 위반을 걸러내기 위해)
  - workflow.md, README.md 갱신

## 0.2.1
- README: 역할표, 화면 배치, 순환, 사용법, 브리프/리포트 규약, 운영하며 배운 것, 재시작/복구 정리

## 0.2.0
- planner 역할 추가 (스펙 초안/계획 제안 전담, 구현 금지)

## 0.1.1
- developer: 빌드 산출물 커밋 금지 규칙 추가 (시험 순환에서 테스터가 pyc 커밋을 잡아냄)

## 0.1.0
- lead, developer, tester 역할 초안
- herdr 패널 기반 spawn/dispatch 스크립트
