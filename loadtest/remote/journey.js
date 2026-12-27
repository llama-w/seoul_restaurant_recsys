// 실제 사용 흐름: 추천 → 가게 상세 → 공개 리스트 → 리스트 상세 → 주인 프로필. 단계 사이 1~3초 쉰다
// (spec/features/infra-loadtest-prod.md)
import { sleep } from "k6";
import exec from "k6/execution";
import { bboxParam, rng, screenBboxAt } from "../lib/screens.js";
import { SYSTEM_TAGS, TREND_STATS, VUS, get, summarize, thresholdsFor } from "./common.js";

const SECONDS = 60;
const NAMES = ["recommend", "place-detail", "lists", "list-detail", "profile"];

export const options = {
  systemTags: SYSTEM_TAGS,
  summaryTrendStats: TREND_STATS,
  scenarios: { measure: { executor: "constant-vus", vus: VUS, duration: `${SECONDS}s` } },
  thresholds: thresholdsFor(["scenario:measure", ...NAMES.map((n) => `name:${n}`)]),
};

let random;
const think = () => sleep(1 + random() * 2);

export default function () {
  if (!random) random = rng(5000 + exec.vu.idInTest);
  const rec = get(`/places/recommend?bbox=${bboxParam(screenBboxAt(random, 15))}&limit=200`, "recommend");
  think();
  const places = (rec && rec.items) || [];
  if (places.length > 0) {
    get(`/places/${places[Math.floor(random() * places.length)].id}`, "place-detail");
    think();
  }
  const lists = get("/places/public-lists?sort=popular", "lists");
  think();
  const items = (lists && lists.items) || [];
  if (items.length === 0) return;
  const detail = get(`/places/public-lists/${items[Math.floor(random() * items.length)].folderId}`, "list-detail");
  think();
  if (detail && detail.owner) get(`/places/profiles/${detail.owner.userId}`, "profile");
  think();
}

export function handleSummary(data) {
  return summarize(data, "journey", [["all", "scenario:measure"], ...NAMES.map((n) => [n, `name:${n}`])], SECONDS);
}
