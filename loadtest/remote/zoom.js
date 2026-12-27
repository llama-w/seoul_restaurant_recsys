// 줌별 추천: 줌 15·13·11 화면을 40초씩 차례로 (spec/features/infra-loadtest-prod.md)
import exec from "k6/execution";
import { rng, screenBboxAt, bboxParam } from "../lib/screens.js";
import { SYSTEM_TAGS, TREND_STATS, VUS, get, summarize, thresholdsFor } from "./common.js";

const SECONDS = 40;
const ZOOMS = [15, 13, 11];

export const options = {
  systemTags: SYSTEM_TAGS,
  summaryTrendStats: TREND_STATS,
  scenarios: Object.fromEntries(
    ZOOMS.map((z, i) => [
      `z${z}`,
      { executor: "constant-vus", vus: VUS, duration: `${SECONDS}s`, startTime: `${i * SECONDS}s`, env: { ZOOM: String(z) } },
    ]),
  ),
  thresholds: thresholdsFor(ZOOMS.map((z) => `scenario:z${z}`)),
};

let random;

export default function () {
  if (!random) random = rng(2000 + exec.vu.idInTest);
  const b = screenBboxAt(random, Number(__ENV.ZOOM));
  get(`/places/recommend?bbox=${bboxParam(b)}&limit=200`, "recommend");
}

export function handleSummary(data) {
  return summarize(data, "zoom", ZOOMS.map((z) => [`z${z}`, `scenario:z${z}`]), SECONDS);
}
