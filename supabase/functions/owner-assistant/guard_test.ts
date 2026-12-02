// Test bộ kiểm số và ngày kinh doanh của owner-assistant. Chạy được bằng cả hai:
//   node --test supabase/functions/owner-assistant/guard_test.ts
//   deno test supabase/functions/owner-assistant/guard_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { businessDayStart } from "./business_day.ts";
import { allowedNumbers, checkAnswer, extractNumbers } from "./guard.ts";

test("businessDayStart: 06:00 giờ VN của ngày kinh doanh chứa now", () => {
  assert.equal(
    businessDayStart(new Date("2026-12-02T03:00:00Z")).toISOString(),
    "2026-12-01T23:00:00.000Z",
  );
  assert.equal(
    businessDayStart(new Date("2026-12-02T22:30:00Z")).toISOString(),
    "2026-12-01T23:00:00.000Z",
  );
});

test("extractNumbers đọc số kiểu Việt và hậu tố k", () => {
  assert.deepEqual(
    extractNumbers("Hao hụt 412.000đ, 3 lần, sữa 1.200 ml, lãi 38k"),
    [412000, 3, 1200, 38000],
  );
  assert.deepEqual(extractNumbers("tăng 12,5%"), [12.5]);
  assert.deepEqual(extractNumbers("doanh thu 1,2 triệu"), [1200000]);
});

test("allowedNumbers đi đệ quy kết quả công cụ và câu hỏi", () => {
  const allowed = allowedNumbers([{ a: 412000, list: [1, 2, 3], d: "2026-12-02" }], "hôm nay");
  for (const n of [412000, 3, 2026, 12, 2]) assert.ok(allowed.has(n), `thiếu ${n}`);
});

test("checkAnswer chấp nhận số có trong dữ liệu, chặn số lạ", () => {
  const allowed = allowedNumbers([{ a: 412000, list: [1, 2, 3], d: "2026-12-02" }], "hôm nay");
  assert.equal(checkAnswer("Tổng 412.000đ trong 3 lần", allowed).ok, true);
  assert.equal(checkAnswer("Tổng 412k", allowed).ok, true);
  assert.equal(checkAnswer("Tổng 412.000", allowed).ok, true);
  assert.deepEqual(checkAnswer("Tổng 500.000đ", allowed), { ok: false, unknown: [500000] });
  assert.equal(checkAnswer("0 hay 1 lần", new Set()).ok, true);
});
