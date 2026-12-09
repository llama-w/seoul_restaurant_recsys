// k6 없이 Node 로 도는 요약 JSON 순수 함수 검사: node loadtest/lib/summary_test.js
import assert from "node:assert/strict";
import { ratio, stats } from "./summary.js";

const cases = [];
const test = (name, fn) => cases.push([name, fn]);

test("비율은 소수 5자리까지 남긴다 (0.99988 이 1 로 뭉개지지 않는다)", () => {
  assert.equal(ratio(0.99988), 0.99988);
  assert.equal(ratio(0.0001234), 0.00012);
  assert.equal(ratio(1), 1);
  assert.equal(ratio(0), 0);
});

test("비율이 없으면 null", () => {
  assert.equal(ratio(undefined), null);
  assert.equal(ratio(null), null);
  assert.equal(ratio(NaN), null);
});

test("stats 의 failedRate 도 비율 자리수를 쓴다", () => {
  const data = {
    metrics: {
      "http_req_duration{scenario:measure}": { values: { "p(50)": 1.234, "p(95)": 5.678, "p(99)": 9.999, max: 12.3456 } },
      "http_reqs{scenario:measure}": { values: { count: 1200 } },
      "http_req_failed{scenario:measure}": { values: { rate: 0.0004567 } },
    },
  };
  const s = stats(data, "scenario:measure", 120);
  assert.equal(s.failedRate, 0.00046);
  assert.equal(s.p95, 5.68);
  assert.equal(s.rps, 10);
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
