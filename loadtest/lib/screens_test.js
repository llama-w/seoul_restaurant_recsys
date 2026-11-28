// k6 없이 Node 로 도는 순수 함수 검사: node loadtest/lib/screens_test.js
import assert from "node:assert/strict";
import { SEOUL, hotTiles, isHot, pickTile, rng, screenBbox, tileBbox, tileOf } from "./screens.js";

const cases = [];
const test = (name, fn) => cases.push([name, fn]);

test("서울시청 z16 타일은 (55883, 25378)", () => {
  assert.deepEqual(tileOf(126.978, 37.5665, 16), { z: 16, x: 55883, y: 25378 });
});

test("같은 시드면 화면 bbox 1000개가 같고, 모두 올바른 순서로 서울 범위 안", () => {
  const gen = () => {
    const r = rng(42);
    return Array.from({ length: 1000 }, () => screenBbox(r));
  };
  const a = gen();
  assert.deepEqual(a, gen());
  for (const b of a) {
    assert.ok(b.minLng < b.maxLng && b.minLat < b.maxLat, JSON.stringify(b));
    assert.ok(b.minLng >= SEOUL.minLng && b.maxLng <= SEOUL.maxLng, JSON.stringify(b));
    assert.ok(b.minLat >= SEOUL.minLat && b.maxLat <= SEOUL.maxLat, JSON.stringify(b));
  }
});

test("타일 bbox 는 place Tile.toBoundingBox 와 같은 경계 (소수 6자리)", () => {
  const b = tileBbox(16, 55883, 25378);
  // place 의 같은 수식(lng = x/2^z·360−180, lat = atan(sinh(π(1−2y/2^z))))으로 구한 값
  assert.equal(b.minLng.toFixed(6), "126.974487");
  assert.equal(b.minLat.toFixed(6), "37.566351");
  assert.equal(b.maxLng.toFixed(6), "126.979980");
  assert.equal(b.maxLat.toFixed(6), "37.570705");
});

test("hot 타일은 50개, 모두 다르다", () => {
  const hot = hotTiles();
  assert.equal(hot.length, 50);
  assert.equal(new Set(hot.map((t) => `${t.z}/${t.x}/${t.y}`)).size, 50);
});

test("타일 선택 10000번 중 hot 비율 0.8 ± 0.02, 나머지도 서울 범위 z16", () => {
  const r = rng(7);
  const hot = hotTiles();
  let hits = 0;
  for (let i = 0; i < 10000; i++) {
    const t = pickTile(r, hot);
    assert.equal(t.z, 16);
    if (isHot(t, hot)) hits++;
    const b = tileBbox(t.z, t.x, t.y);
    assert.ok(b.maxLng > SEOUL.minLng && b.minLng < SEOUL.maxLng && b.maxLat > SEOUL.minLat && b.minLat < SEOUL.maxLat);
  }
  const ratio = hits / 10000;
  assert.ok(Math.abs(ratio - 0.8) <= 0.02, `hot ratio ${ratio}`);
});

let failed = 0;
for (const [name, fn] of cases) {
  try {
    fn();
    console.log(`ok   - ${name}`);
  } catch (e) {
    failed++;
    console.log(`FAIL - ${name}\n       ${e.message}`);
  }
}
console.log(`passed ${cases.length - failed}, failed ${failed}`);
process.exit(failed ? 1 : 0);
