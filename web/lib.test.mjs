// 지도 페이지 순수 함수 단위 테스트 (spec/features/web-map-page.md "순수 함수").
// 실행: docker run --rm -v ./web:/w node:22-alpine node --test /w/lib.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { bboxString, tileRange, parseRecommend, classifyError, countCache, parseTile, boundsAround, isUsableBounds } from "./lib.js";

// 테스트용: 타일 (z, x, y)의 서쪽·북쪽 모서리 좌표 (웹 메르카토르 역변환)
const tileLng = (x, z) => (x / 2 ** z) * 360 - 180;
const tileLat = (y, z) => {
  const n = Math.PI - (2 * Math.PI * y) / 2 ** z;
  return (180 / Math.PI) * Math.atan(Math.sinh(n));
};

test("bbox 문자열: minLng,minLat,maxLng,maxLat (소수 최대 6자리)", () => {
  const bounds = { west: 126.97, south: 37.56, east: 126.99, north: 37.57 };
  assert.equal(bboxString(bounds), "126.97,37.56,126.99,37.57");
});

test("bbox 문자열: 6자리를 넘는 소수는 반올림", () => {
  const bounds = { west: 126.97000049, south: 37.5600001, east: 126.9912345678, north: 37.57 };
  assert.equal(bboxString(bounds), "126.97,37.56,126.991235,37.57");
});

test("서울시청 한 점, 줌 16 -> (55883, 25378) 포함", () => {
  const p = { west: 126.978, south: 37.5665, east: 126.978, north: 37.5665 };
  const r = tileRange(p, 16);
  assert.equal(r.kind, "tiles");
  assert.deepEqual(r.tiles, [{ z: 16, x: 55883, y: 25378 }]);
});

test("줌 12 -> 빈 목록 (호출 없음)", () => {
  const r = tileRange({ west: 126.97, south: 37.56, east: 126.99, north: 37.57 }, 12);
  assert.equal(r.kind, "low-zoom");
  assert.deepEqual(r.tiles, []);
});

test("줌 13에서 31타일을 덮는 화면 -> too-many (호출 없음)", () => {
  const z = 13;
  const x0 = 6985;
  const y0 = 3172;
  // 한 줄(y0)에서 x0 ~ x0+30 의 31타일 안쪽 좌표
  const bounds = {
    west: tileLng(x0, z) + 1e-4,
    east: tileLng(x0 + 31, z) - 1e-4,
    north: tileLat(y0, z) - 1e-4,
    south: tileLat(y0 + 1, z) + 1e-4,
  };
  const r = tileRange(bounds, z);
  assert.equal(r.kind, "too-many");
  assert.deepEqual(r.tiles, []);
});

test("줌 13에서 30타일 화면(6x5) -> 30타일 모두 (상한 포함)", () => {
  const z = 13;
  const x0 = 6985;
  const y0 = 3172;
  const bounds = {
    west: tileLng(x0, z) + 1e-4,
    east: tileLng(x0 + 6, z) - 1e-4,
    north: tileLat(y0, z) - 1e-4,
    south: tileLat(y0 + 5, z) + 1e-4,
  };
  const r = tileRange(bounds, z);
  assert.equal(r.kind, "tiles");
  assert.equal(r.tiles.length, 30);
  assert.deepEqual(r.tiles[0], { z, x: x0, y: y0 });
  assert.deepEqual(r.tiles[29], { z, x: x0 + 5, y: y0 + 4 });
});

test("지도 영역 1060x816px, 줌 16 -> 상한 안 (확대하세요 없음)", () => {
  const b = boundsAround({ lat: 37.5665, lng: 126.978 }, 16, 1060, 816);
  const r = tileRange(b, 16);
  assert.equal(r.kind, "tiles");
  assert.ok(r.tiles.length <= 30);
});

test("타일 경계에 딱 맞는 화면은 이웃 타일을 더하지 않는다", () => {
  const z = 16;
  const bounds = {
    west: tileLng(55883, z),
    east: tileLng(55884, z),
    north: tileLat(25378, z),
    south: tileLat(25379, z),
  };
  assert.deepEqual(tileRange(bounds, z).tiles, [{ z, x: 55883, y: 25378 }]);
});

test("줌 15.6 -> 타일 계산은 줌 15 (내림)", () => {
  const p = { west: 126.978, south: 37.5665, east: 126.978, north: 37.5665 };
  const r = tileRange(p, 15.6);
  assert.deepEqual(r.tiles, [{ z: 15, x: 27941, y: 12689 }]);
});

test("추천 응답 파싱: 순위가 1부터, strategy", () => {
  const body = {
    code: 200,
    result: {
      strategy: "als",
      items: [
        { id: 13, name: "A", category: "CHICKEN", lat: 37.5, lng: 126.9, reviewCount: 16, ratingAvg: 4.63 },
        { id: 313, name: "B", category: "CAFE", lat: 37.6, lng: 127.0, reviewCount: 0, ratingAvg: null },
      ],
    },
  };
  const r = parseRecommend(body);
  assert.equal(r.strategy, "als");
  assert.deepEqual(r.items.map((i) => [i.rank, i.id, i.name]), [[1, 13, "A"], [2, 313, "B"]]);
  assert.equal(r.items[1].ratingAvg, null);
});

test("추천 응답 파싱: items 가 없으면 빈 목록", () => {
  assert.deepEqual(parseRecommend({ code: 200, result: { strategy: "popularity" } }).items, []);
});

test("추천 응답 파싱: 새 strategy(preference)나 모르는 값도 그대로 두고 깨지지 않는다", () => {
  const item = { id: 1, name: "A", category: "JAPANESE", lat: 37.5, lng: 126.9, reviewCount: 3, ratingAvg: 4.5 };
  for (const strategy of ["preference", "something-new"]) {
    const r = parseRecommend({ code: 200, result: { strategy, items: [item] } });
    assert.equal(r.strategy, strategy);
    assert.deepEqual(r.items.map((i) => [i.rank, i.id]), [[1, 1]]);
  }
});

test("오류 분류: 401 GATEWAY_INVALID_TOKEN -> auth-expired", () => {
  const body = { code: 401, result: { errorCode: "GATEWAY_INVALID_TOKEN", message: "x" } };
  assert.equal(classifyError(401, body).kind, "auth-expired");
});

test("오류 분류: 502 Kong 기본 형식 {message} -> upstream", () => {
  const r = classifyError(502, { message: "An invalid response was received from the upstream server" });
  assert.equal(r.kind, "upstream");
  assert.match(r.message, /upstream/);
});

test("오류 분류: 본문이 JSON 이 아니어도 (null) 깨지지 않는다", () => {
  assert.equal(classifyError(503, null).kind, "upstream");
  assert.equal(classifyError(400, null).kind, "client");
});

test("오류 분류: 로그인 실패 401(다른 코드) -> client, 서버 메시지", () => {
  const body = { code: 401, result: { errorCode: "AUTH_INVALID_CREDENTIALS", message: "이메일 또는 비밀번호" } };
  const r = classifyError(401, body);
  assert.equal(r.kind, "client");
  assert.equal(r.message, "이메일 또는 비밀번호");
});

test("X-Cache 개수: HIT/MISS/BYPASS, 없는 값은 무시", () => {
  assert.deepEqual(countCache(["HIT", "MISS", "HIT", "BYPASS", null, "hit"]), { HIT: 3, MISS: 1, BYPASS: 1 });
});

test("타일 응답 파싱: result.items, 없으면 빈 목록", () => {
  assert.deepEqual(parseTile({ code: 200, result: { z: 16, x: 1, y: 2, items: [{ id: 1 }] } }), [{ id: 1 }]);
  assert.deepEqual(parseTile(null), []);
});

test("줌 19 -> 타일 호출 없음 (13~18만)", () => {
  const p = { west: 126.978, south: 37.5665, east: 126.978, north: 37.5665 };
  assert.deepEqual(tileRange(p, 19).tiles, []);
});

test("지도 없이 기본 화면 경계: 중심·줌·픽셀 크기 -> 중심을 가운데 둔 경계", () => {
  const b = boundsAround({ lat: 37.5665, lng: 126.978 }, 15, 400, 300);
  // 줌 15에서 1px = 360 / (256 * 2^15) 경도
  const halfLng = (200 * 360) / (256 * 2 ** 15);
  assert.ok(Math.abs(b.west - (126.978 - halfLng)) < 1e-9);
  assert.ok(Math.abs(b.east - (126.978 + halfLng)) < 1e-9);
  assert.ok(b.south < 37.5665 && b.north > 37.5665);
  // 같은 줌의 타일 범위(작은 화면이라 30타일 이하)가 서울시청 타일을 포함
  const r = tileRange(b, 15);
  assert.ok(r.tiles.some((t) => t.x === 27941 && t.y === 12689));
});

test("빈 경계(지도 크기 0: 남==북 또는 서==동) -> 호출하지 않음", () => {
  // 실제 재현값: #map 높이 0이라 남·북이 같았다 (bbox 400)
  assert.equal(isUsableBounds({ west: 126.955255, south: 37.5665, east: 127.000745, north: 37.5665 }), false);
  assert.equal(isUsableBounds({ west: 126.978, south: 37.56, east: 126.978, north: 37.57 }), false);
  assert.equal(isUsableBounds({ west: 126.99, south: 37.56, east: 126.97, north: 37.57 }), false);
});

test("경계 값이 숫자가 아니거나 없으면 -> 호출하지 않음", () => {
  assert.equal(isUsableBounds(null), false);
  assert.equal(isUsableBounds({ west: NaN, south: 37.56, east: 126.99, north: 37.57 }), false);
  assert.equal(isUsableBounds({ south: 37.56, east: 126.99, north: 37.57 }), false);
});

test("정상 경계 -> 호출함", () => {
  assert.equal(isUsableBounds({ west: 126.97, south: 37.56, east: 126.99, north: 37.57 }), true);
});
