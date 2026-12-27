// 운영 시나리오 공통 (spec/features/infra-loadtest-prod.md). 읽기(GET)만 보낸다.
import http from "k6/http";
import { check } from "k6";
import { metric, output, ratio, stats } from "../lib/summary.js";

export const BASE = `${__ENV.BASE_URL || "https://api.tastile.duckdns.org"}/api/v1`;
export const VUS = Number(__ENV.VUS || 3);

/** url 태그는 요청마다 달라 시계열이 늘어나므로 빼고, name 태그로 묶는다. */
export const SYSTEM_TAGS = ["status", "method", "name", "scenario", "expected_response", "error_code"];
export const TREND_STATS = ["avg", "min", "max", "p(50)", "p(95)", "p(99)"];

/** GET 하나를 보내고 상태 200, 본문 code 200 을 검사한다. 본문(result) 또는 null 을 돌려준다. */
export function get(path, name) {
  const res = http.get(`${BASE}${path}`, { tags: { name } });
  let body = null;
  try {
    body = res.json();
  } catch (_) {
    body = null;
  }
  check(res, {
    "status 200": (r) => r.status === 200,
    "code 200": () => body !== null && body.code === 200,
  });
  return body && body.result;
}

/** 시나리오별 측정값. thresholds 에 이름이 있어야 서브지표가 요약에 남는다. */
export function thresholdsFor(selectors) {
  const t = {};
  for (const sel of selectors) {
    t[`http_req_duration{${sel}}`] = ["max>=0"];
    t[`http_reqs{${sel}}`] = ["count>=0"];
    t[`http_req_failed{${sel}}`] = ["rate<0.01"];
  }
  t["checks"] = ["rate>0.99"];
  return t;
}

/** 운영 측정 조건. 로컬 측정(conditions)과 섞이지 않게 target 을 적는다. */
export function remoteConditions(extra = {}) {
  return {
    target: "prod",
    baseUrl: __ENV.BASE_URL || "https://api.tastile.duckdns.org",
    vus: VUS,
    gitSha: __ENV.GIT_SHA || null,
    sameVmAsServices: false,
    ...extra,
  };
}

export function summarize(data, scenario, parts, seconds) {
  const measure = {};
  for (const [key, sel] of parts) measure[key] = stats(data, sel, seconds);
  return output({
    testid: __ENV.TESTID,
    scenario,
    conditions: remoteConditions({ measureSeconds: seconds }),
    measure: measure[parts[0][0]],
    parts: measure,
    checksRate: ratio(metric(data, "checks").rate),
  });
}
