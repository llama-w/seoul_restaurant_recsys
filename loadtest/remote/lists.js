// 맛집 리스트 탭: 인기순·최신순 → 다음 페이지 → 리스트 상세 (spec/features/infra-loadtest-prod.md)
import exec from "k6/execution";
import { rng } from "../lib/screens.js";
import { SYSTEM_TAGS, TREND_STATS, VUS, get, summarize, thresholdsFor } from "./common.js";

const SECONDS = 60;
const NAMES = ["lists", "lists-next", "list-detail"];

export const options = {
  systemTags: SYSTEM_TAGS,
  summaryTrendStats: TREND_STATS,
  scenarios: { measure: { executor: "constant-vus", vus: VUS, duration: `${SECONDS}s` } },
  thresholds: thresholdsFor(["scenario:measure", ...NAMES.map((n) => `name:${n}`)]),
};

let random;

export default function () {
  if (!random) random = rng(3000 + exec.vu.idInTest);
  const sort = random() < 0.5 ? "popular" : "recent";
  const first = get(`/places/public-lists?sort=${sort}`, "lists");
  if (!first) return;
  const next = first.nextCursor ? get(`/places/public-lists?sort=${sort}&cursor=${encodeURIComponent(first.nextCursor)}`, "lists-next") : null;
  const items = [...(first.items || []), ...((next && next.items) || [])];
  if (items.length === 0) return;
  const pick = items[Math.floor(random() * items.length)];
  get(`/places/public-lists/${pick.folderId}`, "list-detail");
}

export function handleSummary(data) {
  return summarize(data, "lists", [["all", "scenario:measure"], ...NAMES.map((n) => [n, `name:${n}`])], SECONDS);
}
