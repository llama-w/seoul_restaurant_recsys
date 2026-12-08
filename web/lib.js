// 지도 페이지 순수 함수 (spec/features/web-map-page.md). DOM·네이버 지도에 의존하지 않는다.

export const TILE_MIN_ZOOM = 13;
export const TILE_MAX_ZOOM = 18;
export const MAX_TILES = 30;

const round6 = (v) => Number(v.toFixed(6));

/** 지도 경계 {west, south, east, north} -> "minLng,minLat,maxLng,maxLat" (소수 최대 6자리). */
export function bboxString({ west, south, east, north }) {
  return [west, south, east, north].map(round6).join(",");
}

/**
 * 추천·타일을 부를 수 있는 경계인지: 네 값이 모두 유한한 숫자이고 서<동, 남<북.
 * 지도 컨테이너 크기가 0이면 네이버 getBounds()가 남==북(또는 서==동)을 돌려 bbox 400이 난다.
 */
export function isUsableBounds(bounds) {
  if (!bounds || typeof bounds !== "object") return false;
  const { west, south, east, north } = bounds;
  if (![west, south, east, north].every(Number.isFinite)) return false;
  return west < east && south < north;
}

// 웹 메르카토르 (표준 XYZ, 256px 타일). 네이버 지도 v3 기본 지도도 같은 줌·타일 체계다.
const lngToX = (lng, z) => ((lng + 180) / 360) * 2 ** z;
const latToY = (lat, z) => {
  const r = (lat * Math.PI) / 180;
  return ((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * 2 ** z;
};

// 경계 좌표가 타일 경계에 딱 맞으면(동·남쪽) 이웃 타일을 더하지 않도록 끝 번호를 아주 조금 안쪽에서 잰다
const EPS = 1e-9;
const lastIndex = (v, start) => Math.max(start, Math.ceil(v - EPS) - 1);

/**
 * 화면 경계와 줌(실수) -> 화면을 덮는 타일 목록.
 * - 줌은 내림한 정수로 계산한다
 * - 줌이 13 미만(또는 18 초과): {kind: "low-zoom" | "high-zoom", tiles: []}
 * - 30타일 초과: {kind: "too-many", tiles: []}
 * - 그 외: {kind: "tiles", tiles: [{z, x, y}, ...]} (y, x 순)
 */
export function tileRange(bounds, zoom) {
  const z = Math.floor(zoom);
  if (z < TILE_MIN_ZOOM) return { kind: "low-zoom", z, tiles: [] };
  if (z > TILE_MAX_ZOOM) return { kind: "high-zoom", z, tiles: [] };
  const max = 2 ** z - 1;
  const clamp = (v) => Math.min(max, Math.max(0, v));
  const xMinF = lngToX(bounds.west, z);
  const xMaxF = lngToX(bounds.east, z);
  const yMinF = latToY(bounds.north, z);
  const yMaxF = latToY(bounds.south, z);
  const x0 = clamp(Math.floor(xMinF));
  const y0 = clamp(Math.floor(yMinF));
  const x1 = clamp(lastIndex(xMaxF, Math.floor(xMinF)));
  const y1 = clamp(lastIndex(yMaxF, Math.floor(yMinF)));
  const count = (x1 - x0 + 1) * (y1 - y0 + 1);
  if (count > MAX_TILES) return { kind: "too-many", z, tiles: [] };
  const tiles = [];
  for (let y = y0; y <= y1; y++) {
    for (let x = x0; x <= x1; x++) tiles.push({ z, x, y });
  }
  return { kind: "tiles", z, tiles };
}

/** 추천 응답 봉투 -> {strategy, items(rank 1부터)}. */
export function parseRecommend(body) {
  const result = (body && body.result) || {};
  const items = Array.isArray(result.items) ? result.items : [];
  return {
    strategy: result.strategy ?? null,
    items: items.map((item, i) => ({ ...item, rank: i + 1 })),
  };
}

/** 타일 응답 봉투 -> 음식점 목록. */
export function parseTile(body) {
  const items = body && body.result && body.result.items;
  return Array.isArray(items) ? items : [];
}

/**
 * HTTP 오류 분류.
 * - auth-expired: 401 + GATEWAY_INVALID_TOKEN (토큰을 지우고 다시 로그인)
 * - upstream: 5xx (Kong 기본 형식 {message}도 처리)
 * - client: 그 외 4xx
 * 본문이 봉투가 아니거나 null이어도 깨지지 않는다.
 */
export function classifyError(status, body) {
  const result = body && typeof body === "object" ? body.result : null;
  const errorCode = result && typeof result === "object" ? result.errorCode : undefined;
  const message =
    (result && typeof result === "object" && result.message) ||
    (body && typeof body === "object" && body.message) ||
    `HTTP ${status}`;
  if (status === 401 && errorCode === "GATEWAY_INVALID_TOKEN") {
    return { kind: "auth-expired", errorCode, message };
  }
  if (status >= 500) return { kind: "upstream", errorCode, message };
  return { kind: "client", errorCode, message };
}

/** 타일 응답들의 X-Cache 값 -> {HIT, MISS, BYPASS} 개수 (대소문자 무시, 모르는 값·null 무시). */
export function countCache(values) {
  const counts = { HIT: 0, MISS: 0, BYPASS: 0 };
  for (const v of values) {
    const key = typeof v === "string" ? v.toUpperCase() : null;
    if (key in counts) counts[key] += 1;
  }
  return counts;
}

const TILE_PX = 256;
const yToLat = (y, z) => {
  const n = Math.PI - (2 * Math.PI * y) / 2 ** z;
  return (180 / Math.PI) * Math.atan(Math.sinh(n));
};

/** 지도 없이(키 없음) 쓸 화면 경계: 중심 {lat, lng}, 줌, 화면 크기(px) -> {west, south, east, north}. */
export function boundsAround(center, zoom, width, height) {
  const cx = lngToX(center.lng, zoom);
  const cy = latToY(center.lat, zoom);
  const dx = width / 2 / TILE_PX;
  const dy = height / 2 / TILE_PX;
  return {
    west: ((cx - dx) / 2 ** zoom) * 360 - 180,
    east: ((cx + dx) / 2 ** zoom) * 360 - 180,
    north: yToLat(cy - dy, zoom),
    south: yToLat(cy + dy, zoom),
  };
}
