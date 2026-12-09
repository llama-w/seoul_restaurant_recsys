// handleSummary 공통: 측정 구간 수치를 결과 JSON(loadtest/results/<testid>.json)으로 쓴다.
// 서브지표(예: http_req_duration{scenario:measure})는 thresholds 에 이름이 있어야 data.metrics 에 나온다.

const round = (v, digits) =>
  v === undefined || v === null || Number.isNaN(v) ? null : Math.round(v * 10 ** digits) / 10 ** digits;
const num = (v) => round(v, 2);

/** 비율(0~1)은 소수 5자리. 2자리로 반올림하면 0.99988 이 1 로 보인다. */
export const ratio = (v) => round(v, 5);

export function metric(data, name) {
  return (data.metrics[name] || {}).values || {};
}

/** scenario 태그 하나의 요청 수·처리량·응답시간(ms)·실패율. */
export function stats(data, selector, seconds) {
  const d = metric(data, `http_req_duration{${selector}}`);
  const reqs = metric(data, `http_reqs{${selector}}`).count || 0;
  return {
    reqs,
    rps: num(reqs / seconds),
    p50: num(d["p(50)"]),
    p95: num(d["p(95)"]),
    p99: num(d["p(99)"]),
    max: num(d.max),
    failedRate: ratio(metric(data, `http_req_failed{${selector}}`).rate ?? 0),
  };
}

export function conditions(extra = {}) {
  const env = __ENV;
  const n = (v) => (v === undefined || v === "" ? null : Number(v));
  return {
    vus: n(env.VUS),
    measureSeconds: n(env.MEASURE_SECONDS),
    gitSha: env.GIT_SHA || null,
    kongWorkers: n(env.KONG_WORKERS),
    restaurants: n(env.RESTAURANTS),
    modelRunId: n(env.MODEL_RUN_ID),
    dockerCpus: n(env.DOCKER_CPUS),
    dockerMemGiB: n(env.DOCKER_MEM_GIB),
    placeVirtualThreads: env.PLACE_VIRTUAL_THREADS === "true",
    hikariMaxPool: n(env.HIKARI_MAX_POOL),
    sameVmAsServices: true, // k6 와 서비스가 같은 Docker VM CPU 를 나눠 쓴다
    ...extra,
  };
}

/** 결과 파일과 짧은 표준 출력. */
export function output(result) {
  const m = result.measure || {};
  const line = `${result.testid}: reqs=${m.reqs} rps=${m.rps} p50=${m.p50}ms p95=${m.p95}ms p99=${m.p99}ms failed=${m.failedRate}`;
  return {
    [`/results/${result.testid}.json`]: JSON.stringify(result, null, 2) + "\n",
    stdout: line + "\n" + JSON.stringify(result, null, 2) + "\n",
  };
}
