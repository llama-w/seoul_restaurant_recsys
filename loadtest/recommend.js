// 시나리오 1: 추천 (spec/features/infra-loadtest-k6.md). 실행은 sh loadtest/run.sh recommend <VU>
import http from "k6/http";
import { check } from "k6";
import exec from "k6/execution";
import { Counter } from "k6/metrics";
import { bboxParam, rng, screenBbox } from "./lib/screens.js";
import { conditions, metric, output, ratio, stats } from "./lib/summary.js";

const BASE = __ENV.BASE_URL || "http://gateway:8000";
const VUS = Number(__ENV.VUS || 10);
const MEASURE = "2m";
const MEASURE_SECONDS = 120;
// 학습된 합성 유저의 개발 토큰 (issue_tokens.sh 가 실행 직전에 만든다, gitignore)
const TOKENS = JSON.parse(open("./.tokens.json"));

const strategy = new Counter("rec_strategy");

export const options = {
  // url 태그는 화면마다 달라 Prometheus 시계열이 폭증하므로 뺀다 (name 은 endpoint 이름으로 고정)
  systemTags: ["status", "method", "name", "scenario", "expected_response", "error_code"],
  summaryTrendStats: ["avg", "min", "max", "p(50)", "p(95)", "p(99)"],
  scenarios: {
    warmup: { executor: "constant-vus", vus: VUS, duration: "30s" },
    measure: { executor: "constant-vus", vus: VUS, duration: MEASURE, startTime: "30s" },
  },
  thresholds: {
    // 실패 표시만 (중단하지 않음). 아래 count/max 조건은 요약에 서브지표를 남기기 위한 것
    "http_req_failed{scenario:measure}": ["rate<0.01"],
    "checks{scenario:measure}": ["rate>0.99"],
    "http_req_duration{scenario:measure}": ["max>=0"],
    "http_reqs{scenario:measure}": ["count>=0"],
    "rec_strategy{strategy:als}": ["count>=0"],
    "rec_strategy{strategy:popularity}": ["count>=0"],
  },
};

let random;

export default function () {
  // VU 마다 다른 시드 (실행마다 같은 순서)
  if (!random) random = rng(1000 + exec.vu.idInTest);
  const token = TOKENS[exec.vu.idInTest % TOKENS.length];
  const res = http.get(`${BASE}/api/v1/places/recommend?bbox=${bboxParam(screenBbox(random))}&limit=20`, {
    headers: { Authorization: `Bearer ${token}` },
    tags: { endpoint: "recommend", name: "recommend" },
  });
  let body = null;
  try {
    body = res.json();
  } catch (_) {
    body = null;
  }
  const s = (body && body.result && body.result.strategy) || "none";
  if (exec.scenario.name === "measure") strategy.add(1, { strategy: s });
  check(res, {
    "status 200": (r) => r.status === 200,
    "code 200": () => body !== null && body.code === 200,
    "strategy als": () => s === "als",
  });
}

export function handleSummary(data) {
  return output({
    testid: __ENV.TESTID,
    scenario: "recommend",
    conditions: conditions({ measureSeconds: MEASURE_SECONDS }),
    measure: stats(data, "scenario:measure", MEASURE_SECONDS),
    checksRate: ratio(metric(data, "checks{scenario:measure}").rate),
    strategy: {
      als: metric(data, "rec_strategy{strategy:als}").count || 0,
      popularity: metric(data, "rec_strategy{strategy:popularity}").count || 0,
    },
  });
}
