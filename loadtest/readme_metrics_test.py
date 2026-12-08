"""루트 README "수치" 절 검사 (Docker 없이): python3 loadtest/readme_metrics_test.py

- 수치표·가상 스레드 표의 링크와 `sh ...` 명령 파일이 저장소에 있다
- 부하 값(rps, p95, 에러율, 타일 p50/p95·적중률)이 loadtest/results 요약 JSON 과 같다 (반올림만 허용)
- "합성 데이터" 문구가 수치표 바로 위, README 에 "init 단계"·"Kong (예정)" 이 없다
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
README = (ROOT / "README.md").read_text(encoding="utf-8")
failed = 0


def check(ok, name):
    global failed
    print(("ok   - " if ok else "FAIL - ") + name)
    failed += 0 if ok else 1


def section(text, title):
    m = re.search(
        rf"^## {re.escape(title)}\n(.*?)(?=^## )", text, re.DOTALL | re.MULTILINE
    )
    return m.group(1) if m else ""


def load(testid):
    return json.loads(
        (ROOT / "loadtest/results" / f"{testid}.json").read_text(encoding="utf-8")
    )


def has_number(text, value):
    """value 를 그대로 또는 반올림(소수 0~5자리)해 쓴 숫자가 text 에 있다."""
    nums = {float(n.replace(",", "")) for n in re.findall(r"\d[\d,]*\.?\d*", text)}
    return any(round(value, d) in nums for d in range(6))


def row(text, label):
    m = re.search(rf"^\| {re.escape(label)} \|.*$", text, re.MULTILINE)
    return m.group(0) if m else ""


metrics = section(README, "수치")
check(metrics != "", '"수치" 절이 있다')
check(
    0 <= README.find("## 수치") < README.find("## 로컬 실행"),
    '"수치" 절이 "로컬 실행" 앞',
)

# 링크·명령이 실제로 있다
links = re.findall(r"\]\(([^)#]+)\)", metrics)
cmds = re.findall(r"`sh ([^`\s]+)`", metrics)
missing = [p for p in links + cmds if not (ROOT / p).exists()]
check(
    len(links) >= 10 and not missing,
    f"출처 링크·명령 {len(links) + len(cmds)}개가 저장소에 있다 {missing}",
)

# 수치표 5행 각각 출처 칸이 비어 있지 않다
for label in ["데이터 규모", "추천 정확도", "공간 검색", "추천 API", "타일 캐시"]:
    cells = row(metrics, label).split("|")
    check(len(cells) >= 5 and cells[4].strip() != "", f"{label} 행의 출처 칸")

# 부하 값 = 요약 JSON
api = row(metrics, "추천 API")
for testid in ["recommend-1203-2156", "recommend-1203-2159", "recommend-1203-2201"]:
    d = load(testid)
    m = d["measure"]
    ok = (
        has_number(api, m["rps"])
        and has_number(api, m["p95"])
        and m["failedRate"] == 0
        and "에러율 0%" in api
    )
    check(ok, f"추천 API 행 = {testid} (VU {d['conditions']['vus']})")

tiles = load("tiles-1203-2204")
tile_row = row(metrics, "타일 캐시")
want = [
    tiles["byEndpoint"]["bbox"]["p50"],
    tiles["byEndpoint"]["bbox"]["p95"],
    tiles["byEndpoint"]["tile"]["p50"],
    tiles["byEndpoint"]["tile"]["p95"],
    tiles["tile"]["hitRate"],
    tiles["tile"]["hitP95"],
    tiles["tile"]["missP95"],
]
check(all(has_number(tile_row, v) for v in want), "타일 캐시 행 = tiles-1203-2204")

for vu, off, on in [
    (30, "recommend-vt-off-1203-2129", "recommend-vt-on-1203-2134"),
    (50, "recommend-vt-off-1203-2131", "recommend-vt-on-1203-2137"),
]:
    r = row(metrics, str(vu))
    ok = all(
        has_number(r, load(t)["measure"][k]) for t in (off, on) for k in ("rps", "p95")
    )
    check(ok, f"가상 스레드 표 VU {vu} = {off}, {on}")

# 문구
before_table = metrics.split("| 항목 | 값 | 조건 | 출처 |")[0].strip().splitlines()
check(
    bool(before_table) and "합성 데이터" in before_table[-1],
    '"합성 데이터" 문구가 수치표 바로 위',
)
check(
    "init 단계" not in README and "Kong (예정)" not in README,
    '"init 단계", "Kong (예정)" 없음',
)

print(f"failed {failed}")
sys.exit(1 if failed else 0)
