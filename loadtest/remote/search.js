// 검색: 키워드 10개 (spec/features/infra-loadtest-prod.md)
import exec from "k6/execution";
import { rng } from "../lib/screens.js";
import { SYSTEM_TAGS, TREND_STATS, VUS, get, summarize, thresholdsFor } from "./common.js";

const SECONDS = 60;
const KEYWORDS = ["카페", "국밥", "파스타", "치킨", "초밥", "마라탕", "삼겹살", "냉면", "베이커리", "떡볶이"];

export const options = {
  systemTags: SYSTEM_TAGS,
  summaryTrendStats: TREND_STATS,
  scenarios: { measure: { executor: "constant-vus", vus: VUS, duration: `${SECONDS}s` } },
  thresholds: thresholdsFor(["scenario:measure"]),
};

let random;

export default function () {
  if (!random) random = rng(4000 + exec.vu.idInTest);
  const q = KEYWORDS[Math.floor(random() * KEYWORDS.length)];
  get(`/places/search?q=${encodeURIComponent(q)}`, "search");
}

export function handleSummary(data) {
  return summarize(data, "search", [["all", "scenario:measure"]], SECONDS);
}
