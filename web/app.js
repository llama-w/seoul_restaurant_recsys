// 지도 페이지 (spec/features/web-map-page.md): 네이버 지도 + 로그인 + 추천·타일 호출 + 그리기.
// 계산은 lib.js 순수 함수에 두고 여기서는 DOM·네이버 지도·fetch 만 다룬다.
import { bboxString, tileRange, parseRecommend, parseTile, classifyError, countCache, boundsAround, isUsableBounds, MAX_TILES } from "./lib.js";

const CITY_HALL = { lat: 37.5665, lng: 126.978 };
const START_ZOOM = 15;
const DEBOUNCE_MS = 300;
const NAVER_MAPS_URL = "https://oapi.map.naver.com/openapi/v3/maps.js?ncpKeyId=";

const $ = (id) => document.getElementById(id);
const config = window.TASTILE_CONFIG || {};

let token = null; // 메모리에만 둔다 (새로고침하면 로그아웃)
let map = null; // naver.maps.Map, 키가 없으면 null
let markers = []; // 추천 마커
let dots = []; // 타일 점
let controller = null; // 진행 중인 이동의 AbortController
let debounceTimer = null;
let mapAuthFailed = false;

// ---------- 로그인 ----------

function setToken(value, label) {
  token = value || null;
  $("who").textContent = token ? label : "비로그인";
  $("logout").hidden = !token;
}

$("login-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  showError("");
  try {
    const res = await fetch("/api/v1/auth/login", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: $("email").value, password: $("password").value }),
    });
    const body = await readJson(res);
    if (!res.ok) return showError(`로그인 실패: ${classifyError(res.status, body).message}`);
    setToken(body.result.accessToken, $("email").value);
    $("password").value = "";
    refresh();
  } catch (err) {
    showError(`로그인 실패: ${err.message}`);
  }
});

$("token-form").addEventListener("submit", (e) => {
  e.preventDefault();
  const value = $("token").value.trim();
  if (!value) return;
  $("token").value = "";
  setToken(value, "붙여넣은 토큰");
  refresh();
});

$("logout").addEventListener("click", () => {
  setToken(null);
  refresh();
});

$("copy-rid").addEventListener("click", () => {
  const rid = $("st-rid").textContent;
  if (rid && rid !== "-") navigator.clipboard?.writeText(rid);
});

// ---------- 호출 ----------

async function readJson(res) {
  try {
    return await res.json();
  } catch {
    return null;
  }
}

function authHeaders() {
  return token ? { Authorization: `Bearer ${token}` } : {};
}

/** 401 GATEWAY_INVALID_TOKEN 이면 토큰을 지운다. 오류 문구를 돌려준다. */
function handleError(status, body) {
  const err = classifyError(status, body);
  if (err.kind === "auth-expired") {
    setToken(null);
    $("who").textContent = "다시 로그인";
    return "토큰이 만료되었거나 유효하지 않습니다. 다시 로그인하세요.";
  }
  return `${status} ${err.message}`;
}

function currentView() {
  if (map) {
    const b = map.getBounds();
    const sw = b.getSW();
    const ne = b.getNE();
    return { bounds: { west: sw.lng(), south: sw.lat(), east: ne.lng(), north: ne.lat() }, zoom: map.getZoom() };
  }
  // 키 없음: 서울시청 줌 15 기본 화면
  const el = $("map");
  return { bounds: boundsAround(CITY_HALL, START_ZOOM, el.clientWidth || 800, el.clientHeight || 600), zoom: START_ZOOM };
}

function refresh() {
  clearTimeout(debounceTimer);
  debounceTimer = setTimeout(load, DEBOUNCE_MS);
}

async function load() {
  // 이전 이동의 요청이 남아 있으면 취소하고 마지막 결과만 그린다
  if (controller) controller.abort();
  controller = new AbortController();
  const { signal } = controller;
  const { bounds, zoom } = currentView();
  // 지도 크기가 0이면 경계가 비어 있다: 400을 부르지 않고 다음 idle(크기가 잡힌 뒤)을 기다린다
  if (!isUsableBounds(bounds)) return showError("지도 화면 크기를 아직 알 수 없습니다 (경계가 비어 있음)");
  showError("");
  await Promise.all([loadRecommend(bounds, signal), loadTiles(bounds, zoom, signal)]);
}

async function loadRecommend(bounds, signal) {
  const started = performance.now();
  try {
    const res = await fetch(`/api/v1/places/recommend?bbox=${bboxString(bounds)}&limit=20`, {
      headers: authHeaders(),
      signal,
    });
    const body = await readJson(res);
    if (signal.aborted) return;
    $("st-time").textContent = `${Math.round(performance.now() - started)} ms`;
    $("st-rid").textContent = res.headers.get("X-Request-Id") || "-";
    if (!res.ok) {
      showError(handleError(res.status, body));
      return drawRecommend({ strategy: null, items: [] });
    }
    drawRecommend(parseRecommend(body));
  } catch (err) {
    if (err.name !== "AbortError") showError(`추천 호출 실패: ${err.message}`);
  }
}

async function loadTiles(bounds, zoom, signal) {
  const range = tileRange(bounds, zoom);
  if (range.kind === "too-many") {
    drawDots([]);
    return ($("st-tiles").textContent = `확대하세요 (타일 ${MAX_TILES}개 초과)`);
  }
  if (range.kind !== "tiles") {
    drawDots([]);
    return ($("st-tiles").textContent = "줌 13~18에서만 표시");
  }
  try {
    const results = await Promise.all(
      range.tiles.map(async ({ z, x, y }) => {
        const res = await fetch(`/api/v1/places/tiles/${z}/${x}/${y}`, { headers: authHeaders(), signal });
        const body = await readJson(res);
        return { cache: res.headers.get("X-Cache"), items: res.ok ? parseTile(body) : [] };
      }),
    );
    if (signal.aborted) return;
    const c = countCache(results.map((r) => r.cache));
    $("st-tiles").textContent = `z${range.z} ${range.tiles.length}개 · HIT ${c.HIT} / MISS ${c.MISS} / BYPASS ${c.BYPASS}`;
    drawDots(results.flatMap((r) => r.items));
  } catch (err) {
    if (err.name !== "AbortError") $("st-tiles").textContent = `타일 호출 실패: ${err.message}`;
  }
}

// ---------- 그리기 ----------

function showError(text) {
  $("st-error").textContent = text;
}

function drawRecommend({ strategy, items }) {
  $("st-strategy").textContent = strategy || "-";
  markers.forEach((m) => m.setMap(null));
  markers = [];
  const list = $("list");
  list.replaceChildren();
  items.forEach((item) => {
    const li = document.createElement("li");
    const rank = document.createElement("span");
    rank.className = "rank";
    rank.textContent = item.rank;
    const text = document.createElement("div");
    const name = document.createElement("div");
    name.textContent = item.name;
    const meta = document.createElement("div");
    meta.className = "meta";
    const rating = item.ratingAvg == null ? "평점 없음" : `★ ${Number(item.ratingAvg).toFixed(2)}`;
    meta.textContent = `${item.category} · ${rating} · 리뷰 ${item.reviewCount}`;
    text.append(name, meta);
    li.append(rank, text);
    li.addEventListener("click", () => highlight(item.rank, true));
    list.append(li);
    if (map) markers.push(makeMarker(item));
  });
}

function makeMarker(item) {
  const marker = new naver.maps.Marker({
    position: new naver.maps.LatLng(item.lat, item.lng),
    map,
    zIndex: 100 - item.rank,
    icon: { content: `<div class="pin" data-rank="${item.rank}">${item.rank}</div>`, anchor: new naver.maps.Point(12, 12) },
  });
  naver.maps.Event.addListener(marker, "click", () => highlight(item.rank, false));
  return marker;
}

function highlight(rank, fromList) {
  [...$("list").children].forEach((li, i) => li.classList.toggle("active", i + 1 === rank));
  document.querySelectorAll(".pin").forEach((el) => el.classList.toggle("active", Number(el.dataset.rank) === rank));
  if (!fromList) $("list").children[rank - 1]?.scrollIntoView({ block: "nearest" });
}

function drawDots(items) {
  dots.forEach((d) => d.setMap(null));
  dots = [];
  if (!map) return;
  dots = items.map(
    (p) =>
      new naver.maps.Marker({
        position: new naver.maps.LatLng(p.lat, p.lng),
        map,
        zIndex: 1,
        clickable: false,
        icon: { content: '<div class="dot"></div>', anchor: new naver.maps.Point(4, 4) },
      }),
  );
}

// ---------- 지도 ----------

function showMapNote(text) {
  const note = $("map-note");
  note.textContent = text;
  note.hidden = !text;
}

function initMap() {
  if (mapAuthFailed) return;
  map = new naver.maps.Map("map", {
    center: new naver.maps.LatLng(CITY_HALL.lat, CITY_HALL.lng),
    zoom: START_ZOOM,
  });
  naver.maps.Event.addListener(map, "idle", refresh);
  refresh();
}

// 네이버 지도 인증 실패(키 오류, 서비스 URL 미등록) 시 지도 스크립트가 부르는 전역 함수
// 지도를 버리고 키 없을 때처럼 기본 화면으로 목록만 보여 준다 (인증 실패한 지도의 경계는 비어 있어 bbox 400)
window.navermap_authFailure = () => {
  mapAuthFailed = true;
  showMapNote("네이버 지도 인증 실패 (Client ID, NCP 콘솔의 Web 서비스 URL 확인)");
  const broken = map;
  map = null;
  markers = [];
  dots = [];
  try {
    broken?.destroy();
  } catch {
    // 인증 실패한 지도는 정리 중 오류가 날 수 있다. 목록 동작에는 영향 없음
  }
  refresh();
};

if (config.naverClientId) {
  const script = document.createElement("script");
  script.src = NAVER_MAPS_URL + encodeURIComponent(config.naverClientId);
  script.onload = initMap;
  script.onerror = () => {
    showMapNote("네이버 지도 스크립트를 불러오지 못했습니다");
    refresh();
  };
  document.head.append(script);
} else {
  showMapNote("네이버 지도 키 없음 (.env.dev의 NAVER_MAP_CLIENT_ID)");
  refresh();
}
