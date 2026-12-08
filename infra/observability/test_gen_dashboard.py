"""gen_dashboard.py 검사 (표준 라이브러리만, Docker 불필요).

    python3 -m unittest infra/observability/test_gen_dashboard.py
"""

import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
GEN = HERE / "gen_dashboard.py"
COMMITTED = HERE / "grafana" / "dashboards" / "tastile.json"
PINO_NAMES = ["reqId", "res_statusCode", "responseTime", "req_url", '"msg"', "req_method", "user_sn"]
REQUIRED_TITLES = ["타일 캐시 적중률", "추천 전략 비율", "추천 폴백", "worker 처리", "k6 p95", "k6 처리량", "k6 에러율"]


def generate() -> tuple[str, dict]:
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "dash.json"
        subprocess.run([sys.executable, str(GEN), str(out)], check=True, capture_output=True)
        text = out.read_text(encoding="utf-8")
    return text, json.loads(text)


def all_panels(dash: dict) -> list[dict]:
    out = []
    for p in dash["panels"]:
        out.append(p)
        out.extend(p.get("panels", []))
    return out


class GenDashboardTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text, cls.dash = generate()
        cls.panels = [p for p in all_panels(cls.dash) if p["type"] != "row"]

    def test_valid_json_and_every_panel_uses_loki_or_prometheus(self):
        self.assertEqual("tastile", self.dash["uid"])
        for p in self.panels:
            self.assertIn(p["datasource"]["uid"], {"loki", "prometheus"}, p["title"])
            for t in p["targets"]:
                self.assertEqual(p["datasource"]["uid"], t["datasource"]["uid"], p["title"])

    def test_committed_dashboard_matches_generator(self):
        self.assertEqual(COMMITTED.read_text(encoding="utf-8"), self.text)

    def test_loki_queries_have_no_pino_field_names(self):
        exprs = [t["expr"] for p in self.panels for t in p["targets"] if t["datasource"]["uid"] == "loki"]
        self.assertTrue(exprs)
        for expr in exprs:
            for name in PINO_NAMES:
                self.assertNotIn(name, expr, expr)

    def test_required_panel_titles(self):
        titles = " | ".join(p["title"] for p in self.panels)
        for title in REQUIRED_TITLES:
            self.assertIn(title, titles)

    def test_k6_queries_use_remote_write_names_and_split_by_testid(self):
        # k6 1.x experimental-prometheus-rw 가 실제로 쓰는 이름 (K6_PROMETHEUS_RW_TREND_STATS=p(50),p(95),p(99),max)
        known = {"k6_http_reqs_total", "k6_http_req_duration_p95", "k6_http_req_duration_p99", "k6_vus"}
        exprs = [t["expr"] for p in self.panels for t in p["targets"] if t["datasource"]["uid"] == "prometheus"]
        self.assertTrue(exprs)
        for expr in exprs:
            names = set(re.findall(r"\bk6_[a-z0-9_]+", expr))
            self.assertTrue(names, expr)
            self.assertLessEqual(names, known, expr)
            self.assertIn('testid=~"$testid"', expr)
            self.assertIn("by (testid", expr)  # 여러 실행을 고르면 실행별 선으로 나눈다

    def test_k6_error_rate_is_weighted_by_requests(self):
        # k6_http_req_failed_rate 는 status 별 시리즈라 평균하면 요청 수 가중이 아니다 (200 시리즈 0, 5xx 시리즈 1)
        err = next(p for p in self.panels if p["title"] == "k6 에러율")
        expr = err["targets"][0]["expr"]
        self.assertNotIn("k6_http_req_failed_rate", expr)
        self.assertIn('expected_response="false"', expr)
        self.assertIn("k6_http_reqs_total", expr)

    def test_request_id_search_variable_and_trace_panel(self):
        names = [v["name"] for v in self.dash["templating"]["list"]]
        self.assertIn("requestId", names)  # 화면의 '요청 id' 칸
        trace = [p for p in self.panels if p["type"] == "logs" and "$requestId" in p["targets"][0]["expr"]]
        self.assertEqual(1, len(trace))


if __name__ == "__main__":
    unittest.main()
