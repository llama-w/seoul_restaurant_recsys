// 시나리오 2: 타일 캐시 전/후 (spec/features/infra-loadtest-k6.md). 실행은 sh loadtest/run.sh tiles <VU>
// 같은 DB 쿼리를 캐시 없이 타는 bbox API(before) 와 타일 API(after) 를 비교한다.
import http from "k6/http";
import { check } from "k6";
import exec from "k6/execution";
import { Rate, Trend } from "k6/metrics";
import { bboxParam, hotTiles, pickTile, rng, tileBbox } from "./lib/screens.js";
import { conditions, metric, output, ratio, stats } from "./lib/summary.js";

const BASE = __ENV.BASE_URL || "http://gateway:8000";
const VUS = Number(__ENV.VUS || 10);
const PHASE_SECONDS = 120;
const HOT = hotTiles();

const tileCacheHit = new Rate("tile_cache_hit");
const tileDuration = new Trend("tile_duration", true);

export const options = {
  systemTags: ["status", "method", "name", "scenario", "expected_response", "error_code"],
  summaryTrendStats: ["avg", "min", "max", "p(50)", "p(95)", "p(99)"],
  scenarios: {
    warmup: { executor: "constant-vus", vus: VUS, duration: "30s", exec: "warmup" },
    before: { executor: "constant-vus", vus: VUS, duration: "2m", startTime: "30s", exec: "bbox" },
    after: { executor: "constant-vus", vus: VUS, duration: "2m", startTime: "2m30s", exec: "tile" },
  },
  thresholds: {
    "http_req_failed{scenario:before}": ["rate<0.01"],
    "http_req_failed{scenario:after}": ["rate<0.01"],
    "http_req_duration{scenario:before}": ["max>=0"],
    "http_req_duration{scenario:after}": ["max>=0"],
    "http_reqs{scenario:before}": ["count>=0"],
    "http_reqs{scenario:after}": ["count>=0"],
    "tile_cache_hit": ["rate>=0"],
    "tile_duration{cache:HIT}": ["max>=0"],
    "tile_duration{cache:MISS}": ["max>=0"],
  },
};

let random;

function nextTile() {
  if (!random) random = rng(2000 + exec.vu.idInTest);
  return pickTile(random, HOT);
}

function callBbox(t) {
  const b = tileBbox(t.z, t.x, t.y);
  const res = http.get(`${BASE}/api/v1/places?bbox=${bboxParam(b)}&limit=100`, {
    tags: { endpoint: "bbox", name: "bbox" },
  });
  check(res, { "bbox 200": (r) => r.status === 200 });
}

function callTile(t, record) {
  const res = http.get(`${BASE}/api/v1/places/tiles/${t.z}/${t.x}/${t.y}`, {
    tags: { endpoint: "tile", name: "tile" },
  });
  const cache = res.headers["X-Cache"] || "NONE";
  if (record) {
    tileCacheHit.add(cache === "HIT");
    tileDuration.add(res.timings.duration, { cache });
  }
  check(res, { "tile 200": (r) => r.status === 200 });
}

// warmup: 두 API 반반 (DB 버퍼 캐시를 데운다. 타일 캐시도 일부 채워진다)
export function warmup() {
  const t = nextTile();
  if (random() < 0.5) callBbox(t);
  else callTile(t, false);
}

export function bbox() {
  callBbox(nextTile());
}

export function tile() {
  callTile(nextTile(), true);
}

export function handleSummary(data) {
  const ms = (v) => (v === undefined ? null : Math.round(v * 100) / 100);
  const before = stats(data, "scenario:before", PHASE_SECONDS);
  const after = stats(data, "scenario:after", PHASE_SECONDS);
  return output({
    testid: __ENV.TESTID,
    scenario: "tiles",
    conditions: conditions({ measureSeconds: PHASE_SECONDS }),
    measure: after,
    byEndpoint: { bbox: before, tile: after },
    tile: {
      hitRate: ratio(metric(data, "tile_cache_hit").rate),
      hitP95: ms(metric(data, "tile_duration{cache:HIT}")["p(95)"]),
      missP95: ms(metric(data, "tile_duration{cache:MISS}")["p(95)"]),
    },
  });
}
