// 부하 테스트 입력 생성 (순수 함수, k6·Node 양쪽에서 import). spec/features/infra-loadtest-k6.md
// 화면 bbox 와 z16 타일 번호는 place 의 Tile(웹 메르카토르 XYZ)과 같은 수식을 쓴다.

export const SEOUL = { minLng: 126.76, maxLng: 127.18, minLat: 37.41, maxLat: 37.7 };

// 서울 중심점 20곳 (lng, lat). 순서가 시드 고정 난수 결과를 정하므로 바꾸지 않는다
export const CENTERS = [
  ["강남역", 127.0276, 37.4979],
  ["홍대입구", 126.9245, 37.5572],
  ["종각", 126.9832, 37.5701],
  ["성수", 127.0557, 37.5446],
  ["여의도", 126.9246, 37.5219],
  ["서울시청", 126.978, 37.5665],
  ["잠실", 127.1, 37.5133],
  ["신촌", 126.9368, 37.5551],
  ["이태원", 126.9946, 37.5345],
  ["건대입구", 127.07, 37.5404],
  ["왕십리", 127.0374, 37.5612],
  ["명동", 126.9856, 37.5637],
  ["혜화", 127.0019, 37.5822],
  ["노원", 127.0617, 37.6542],
  ["구로디지털단지", 126.9014, 37.4852],
  ["사당", 126.9816, 37.4766],
  ["신림", 126.9294, 37.4842],
  ["영등포", 126.9058, 37.5157],
  ["목동", 126.8752, 37.5263],
  ["합정", 126.9139, 37.5495],
];

const SCREEN_W = 0.02; // 경도 폭 (약 1.8km, 줌 15 화면 근사)
const SCREEN_H = 0.012; // 위도 높이 (약 1.3km)
const JITTER_M = 300;
const M_PER_DEG_LAT = 111320;
export const TILE_ZOOM = 16;
const HOT_COUNT = 50;
const HOT_RATIO = 0.8;

/** 시드 고정 난수 (mulberry32). 반환 함수는 [0, 1) 실수. */
export function rng(seed) {
  let a = seed >>> 0;
  return function () {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** 중심점 하나를 고르고 ±300m 흔든 뒤 0.02° × 0.012° 화면 bbox. */
export function screenBbox(random) {
  const [, lng0, lat0] = CENTERS[Math.floor(random() * CENTERS.length)];
  const dLat = ((random() * 2 - 1) * JITTER_M) / M_PER_DEG_LAT;
  const dLng = ((random() * 2 - 1) * JITTER_M) / (M_PER_DEG_LAT * Math.cos((lat0 * Math.PI) / 180));
  const lng = lng0 + dLng;
  const lat = lat0 + dLat;
  return { minLng: lng - SCREEN_W / 2, minLat: lat - SCREEN_H / 2, maxLng: lng + SCREEN_W / 2, maxLat: lat + SCREEN_H / 2 };
}

/** 줌별 화면 가로 폭(경도 °). 세로는 가로의 0.6배 (spec/features/infra-loadtest-prod.md) */
export const ZOOM_WIDTH = { 15: 0.02, 13: 0.08, 11: 0.32 };
const ZOOM_ASPECT = 0.6;

const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);

/** 줌 화면 bbox. 중심점은 CENTERS 에서 고르고 흔들림은 screenBbox 와 같다. 서울 경계 안으로 자른다. */
export function screenBboxAt(random, zoom) {
  const w = ZOOM_WIDTH[zoom];
  if (w === undefined) throw new Error(`zoom ${zoom} 은 지원하지 않는다 (15, 13, 11)`);
  const h = w * ZOOM_ASPECT;
  const [, lng0, lat0] = CENTERS[Math.floor(random() * CENTERS.length)];
  const dLat = ((random() * 2 - 1) * JITTER_M) / M_PER_DEG_LAT;
  const dLng = ((random() * 2 - 1) * JITTER_M) / (M_PER_DEG_LAT * Math.cos((lat0 * Math.PI) / 180));
  const lng = lng0 + dLng;
  const lat = lat0 + dLat;
  return {
    minLng: clamp(lng - w / 2, SEOUL.minLng, SEOUL.maxLng),
    minLat: clamp(lat - h / 2, SEOUL.minLat, SEOUL.maxLat),
    maxLng: clamp(lng + w / 2, SEOUL.minLng, SEOUL.maxLng),
    maxLat: clamp(lat + h / 2, SEOUL.minLat, SEOUL.maxLat),
  };
}

export function bboxParam(b) {
  return [b.minLng, b.minLat, b.maxLng, b.maxLat].map((v) => v.toFixed(6)).join(",");
}

/** 좌표를 포함하는 z 타일 (place Tile.containing 과 같은 수식). */
export function tileOf(lng, lat, z) {
  const n = 2 ** z;
  const latRad = (lat * Math.PI) / 180;
  const x = Math.min(n - 1, Math.max(0, Math.floor(((lng + 180) / 360) * n)));
  const y = Math.min(
    n - 1,
    Math.max(0, Math.floor(((1 - Math.log(Math.tan(latRad) + 1 / Math.cos(latRad)) / Math.PI) / 2) * n)),
  );
  return { z, x, y };
}

const lngOf = (x, z) => (x / 2 ** z) * 360 - 180;
const latOf = (y, z) => (Math.atan(Math.sinh(Math.PI * (1 - (2 * y) / 2 ** z))) * 180) / Math.PI;

/** 타일 bbox (place Tile.toBoundingBox 와 같은 경계: 서·북 = (x, y), 동·남 = (x+1, y+1)). */
export function tileBbox(z, x, y) {
  return { minLng: lngOf(x, z), minLat: latOf(y + 1, z), maxLng: lngOf(x + 1, z), maxLat: latOf(y, z) };
}

/** 중심점 주변 z16 hot 타일 50개 (중심 타일, 동, 남, 서, 북 … 순으로 돌아가며 채운다). */
export function hotTiles() {
  const offsets = [[0, 0], [1, 0], [0, 1], [-1, 0], [0, -1], [1, 1]];
  const seen = new Set();
  const out = [];
  for (const [dx, dy] of offsets) {
    for (const [, lng, lat] of CENTERS) {
      const c = tileOf(lng, lat, TILE_ZOOM);
      const t = { z: TILE_ZOOM, x: c.x + dx, y: c.y + dy };
      const key = `${t.x}/${t.y}`;
      if (!seen.has(key)) {
        seen.add(key);
        out.push(t);
      }
      if (out.length === HOT_COUNT) return out;
    }
  }
  return out;
}

export function isHot(tile, hot) {
  return hot.some((t) => t.z === tile.z && t.x === tile.x && t.y === tile.y);
}

/** 80% 는 hot 타일 중 하나, 20% 는 서울 범위의 무작위 z16 타일. */
export function pickTile(random, hot) {
  if (random() < HOT_RATIO) return hot[Math.floor(random() * hot.length)];
  const lng = SEOUL.minLng + random() * (SEOUL.maxLng - SEOUL.minLng);
  const lat = SEOUL.minLat + random() * (SEOUL.maxLat - SEOUL.minLat);
  return tileOf(lng, lat, TILE_ZOOM);
}
