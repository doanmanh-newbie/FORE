// Test vòng lặp AI ↔ công cụ với LlmProvider giả theo kịch bản:
//   node --test supabase/functions/owner-assistant/orchestrator_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { answerQuestion, TOO_MANY_TOOLS_TEXT, UNSURE_TEXT } from "./orchestrator.ts";
import { REFUSAL_TEXT, SYSTEM_PROMPT, WHY_DISCLAIMER } from "./prompt.ts";
import type { LlmMessage, LlmProvider, LlmStep } from "./llm/types.ts";
import type { ToolSpec } from "./tools.ts";

const NOW = new Date("2026-12-02T05:00:00Z");
const ASK: LlmMessage[] = [{ role: "user", text: "hôm nay hao hụt bao nhiêu?" }];

function scripted(steps: LlmStep[]) {
  const seen: LlmMessage[][] = [];
  const llm: LlmProvider = {
    next(_system: string, messages: LlmMessage[], _tools: ToolSpec[]) {
      seen.push(messages.map((m) => ({ ...m })));
      const s = steps.shift();
      if (!s) throw new Error("hết kịch bản");
      return Promise.resolve(s);
    },
  };
  return { llm, seen };
}

const wasteRpc = (fn: string) =>
  Promise.resolve(fn === "inv_waste_overview" ? { total_cost: 412000, count: 3 } : {});
const call = (id: string, name: string, args: Record<string, unknown> = {}): LlmStep => ({
  kind: "tool_calls",
  calls: [{ id, name, args }],
});
const final = (answer: string, extra: Record<string, unknown> = {}): LlmStep => ({
  kind: "final",
  json: { answer, sources: ["kho_hao_hut"], facts: [], ...extra },
});

test("hao_hut rồi final có số trong dữ liệu → verified, nguồn có nhãn", async () => {
  const { llm } = scripted([call("c1", "hao_hut"), final("Hôm nay 3 lần, tổng 412.000đ.")]);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.equal(r.verified, true);
  assert.equal(r.answer, "Hôm nay 3 lần, tổng 412.000đ.");
  assert.deepEqual(r.sources, [{ code: "kho_hao_hut", label: "Kho → Hao hụt" }]);
});

test("final có số lạ → câu chưa chắc, giữ nguồn", async () => {
  const { llm } = scripted([call("c1", "hao_hut"), final("Tổng 500.000đ.")]);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.equal(r.verified, false);
  assert.equal(r.answer, UNSURE_TEXT);
  assert.equal(UNSURE_TEXT, "Mình chưa chắc con số này, bạn mở màn nguồn để xem.");
  assert.deepEqual(r.sources, [{ code: "kho_hao_hut", label: "Kho → Hao hụt" }]);
});

test("đòi gọi công cụ lần thứ 7 → dừng", async () => {
  const steps = Array.from({ length: 7 }, (_, i) => call(`c${i}`, "hao_hut"));
  const { llm } = scripted(steps);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.equal(r.answer, TOO_MANY_TOOLS_TEXT);
  assert.equal(TOO_MANY_TOOLS_TEXT, "Câu hỏi này cần tra quá nhiều dữ liệu, bạn hỏi cụ thể hơn nhé.");
});

test("nguồn lạ bị lọc; luôn gộp nguồn của công cụ đã gọi, không trùng", async () => {
  const { llm } = scripted([
    { kind: "tool_calls", calls: [{ id: "a", name: "hao_hut", args: {} }, { id: "b", name: "doi_ngu", args: {} }] },
    final("Có 3 lần hao hụt.", { sources: ["kho_hao_hut", "man_la", "kho_hao_hut"] }),
  ]);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.deepEqual(r.sources.map((s) => s.code), ["kho_hao_hut", "nhan_vien"]);
});

test("facts trỏ id lạ hoặc giá trị không qua kiểm số bị bỏ", async () => {
  const { llm } = scripted([
    call("c1", "hao_hut"),
    final("Tổng 412.000đ.", {
      facts: [
        { label: "hao hụt hôm nay", value: "412.000đ", tool_call_id: "c1" },
        { label: "bịa", value: "412.000đ", tool_call_id: "khong_co" },
        { label: "sai số", value: "999.000đ", tool_call_id: "c1" },
      ],
    }),
  ]);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.deepEqual(r.facts, [{ label: "hao hụt hôm nay", value: "412.000đ" }]);
});

test("runTool ném lỗi → model nhận tool_result {error}, vòng lặp không sập", async () => {
  const { llm, seen } = scripted([call("c1", "khong_ton_tai"), final("Chưa có dữ liệu.")]);
  const r = await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  assert.equal(r.answer, "Chưa có dữ liệu.");
  const last = seen[1][seen[1].length - 1];
  assert.equal(last.role, "tool_result");
  assert.deepEqual((last as { result: unknown }).result, { tool_call_id: "c1", error: "UNKNOWN_TOOL" });
});

test("14 tin đầu vào → llm chỉ nhận 10 tin cuối", async () => {
  const many: LlmMessage[] = Array.from({ length: 14 }, (_, i) => ({
    role: i % 2 === 0 ? "user" : "assistant",
    text: `tin ${i}`,
  }) as LlmMessage);
  const { llm, seen } = scripted([final("Xin chào.")]);
  await answerQuestion({ messages: many, rpc: wasteRpc, llm, now: NOW });
  assert.equal(seen[0].length, 10);
  assert.equal((seen[0][0] as { text: string }).text, "tin 4");
});

test("SYSTEM_PROMPT có câu từ chối, câu tại sao, giữ nguyên số và đơn vị, không quy lỗi", () => {
  for (const s of [REFUSAL_TEXT, WHY_DISCLAIMER, "giữ nguyên số và đơn vị", "không quy lỗi"]) {
    assert.ok(SYSTEM_PROMPT.includes(s), `thiếu: ${s}`);
  }
});

test("câu tại sao: nêu hai số có trong dữ liệu → verified; thêm hiệu tự tính → không", async () => {
  const trendRpc = (fn: string) =>
    Promise.resolve(fn === "owner_sales_trend"
      ? [{ business_start: "2026-11-30T23:00:00Z", sales: 1800000 }, { business_start: "2026-12-01T23:00:00Z", sales: 1250000 }]
      : {});
  const why: LlmMessage[] = [{ role: "user", text: "Tại sao hôm nay bán ít?" }];
  const good = `Hôm nay 1.250.000đ, hôm qua 1.800.000đ.\n- Doanh thu thấp hơn hôm qua.\n${WHY_DISCLAIMER}`;
  let s = scripted([call("t", "doanh_thu_theo_ngay", { so_ngay: 2 }), final(good, { sources: ["tong_quan"] })]);
  let r = await answerQuestion({ messages: why, rpc: trendRpc, llm: s.llm, now: NOW });
  assert.equal(r.verified, true);
  assert.equal(r.answer, good);

  const bad = `Hôm nay 1.250.000đ, hôm qua 1.800.000đ, giảm 550.000đ.\n${WHY_DISCLAIMER}`;
  s = scripted([call("t", "doanh_thu_theo_ngay", { so_ngay: 2 }), final(bad, { sources: ["tong_quan"] })]);
  r = await answerQuestion({ messages: why, rpc: trendRpc, llm: s.llm, now: NOW });
  assert.equal(r.verified, false);
});

test("tool_result gửi cho model có tool_call_id để facts trỏ về được", async () => {
  const { llm, seen } = scripted([call("c1", "hao_hut"), final("Có 3 lần.")]);
  await answerQuestion({ messages: ASK, rpc: wasteRpc, llm, now: NOW });
  const last = seen[1][seen[1].length - 1] as { result: { tool_call_id?: string } };
  assert.equal(last.result.tool_call_id, "c1");
});

test("lịch sử cắt 10 tin không bắt đầu bằng tin trợ lý", async () => {
  const many: LlmMessage[] = Array.from({ length: 11 }, (_, i) => ({
    role: i % 2 === 0 ? "user" : "assistant",
    text: `tin ${i}`,
  }) as LlmMessage);
  const { llm, seen } = scripted([final("Xin chào.")]);
  await answerQuestion({ messages: many, rpc: wasteRpc, llm, now: NOW });
  assert.equal(seen[0][0].role, "user");
  assert.equal((seen[0][0] as { text: string }).text, "tin 2");
});

test("câu đếm nhân viên sau doi_ngu → verified", async () => {
  const teamRpc = (fn: string) =>
    Promise.resolve(
      fn === "team_overview"
        ? {
            members: [
              { full_name: "An", role: "staff", joined_at: "2026-11-15", active: true },
              { full_name: "Bình", role: "cashier", joined_at: "2026-11-16", active: true },
              { full_name: "Chi", role: "staff", joined_at: "2026-11-17", active: false },
              { full_name: "Dũng", role: "staff", joined_at: "2026-11-18", active: false },
            ],
          }
        : {},
    );
  const { llm } = scripted([
    call("t1", "doi_ngu"),
    final("Quán có 4 nhân viên, 2 đang làm.", { sources: ["nhan_vien"] }),
  ]);
  const r = await answerQuestion({
    messages: [{ role: "user", text: "Quán có tổng bao nhiêu nhân viên?" }],
    rpc: teamRpc,
    llm,
    now: NOW,
  });
  assert.equal(r.verified, true);
  assert.equal(r.answer, "Quán có 4 nhân viên, 2 đang làm.");
});

test("SYSTEM_PROMPT có hướng dẫn dùng app và gạch đầu dòng", () => {
  assert.ok(SYSTEM_PROMPT.includes("Đối soát"));
  assert.ok(SYSTEM_PROMPT.includes("ra_soat_hom_nay"));
  assert.ok(SYSTEM_PROMPT.includes("danh_sach_quan"));
  assert.ok(SYSTEM_PROMPT.includes("Bắt đầu nhanh"));
  assert.ok(SYSTEM_PROMPT.includes("3–6 gạch đầu dòng"));
});

test("câu hỏi có mấy quán sau danh_sach_quan → verified", async () => {
  const shopsRpc = (fn: string) =>
    Promise.resolve(
      fn === "my_shops"
        ? [
            { shop_id: "s1", shop_name: "Fore A", staff_id: "u1", role: "owner", display_name: "An", is_current: true },
            { shop_id: "s2", shop_name: "Fore B", staff_id: "u2", role: "owner", display_name: "An", is_current: false },
          ]
        : {},
    );
  const { llm } = scripted([
    call("q1", "danh_sach_quan"),
    final("Bạn hiện có 2 quán, đang xem Fore A.", { sources: ["tong_quan"] }),
  ]);
  const r = await answerQuestion({
    messages: [{ role: "user", text: "hiện tại tôi có mấy quán" }],
    rpc: shopsRpc,
    llm,
    now: NOW,
  });
  assert.equal(r.verified, true);
  assert.equal(r.answer, "Bạn hiện có 2 quán, đang xem Fore A.");
});

test("chi_tiet_doi_soat và kho_va_nguyen_lieu gắn target vào sources", async () => {
  const rpc = (fn: string) =>
    Promise.resolve(fn === "inv_catalog" ? [{ name: "Sữa tươi", stock: 200 }] : []);
  const { llm } = scripted([
    {
      kind: "tool_calls",
      calls: [
        { id: "c1", name: "chi_tiet_doi_soat", args: { shift_id: "shift-99" } },
        { id: "c2", name: "kho_va_nguyen_lieu", args: { tu_khoa: "Sữa" } },
      ],
    },
    final("Đã kiểm tra ca và sữa.", { sources: ["doi_soat", "kho_nguyen_lieu"] }),
  ]);
  const r = await answerQuestion({
    messages: [{ role: "user", text: "xem ca và sữa" }],
    rpc,
    llm,
    now: NOW,
  });
  assert.equal(r.sources.find((s) => s.code === "doi_soat")?.target, "shift-99");
  assert.equal(r.sources.find((s) => s.code === "kho_nguyen_lieu")?.target, "Sữa");
});

test("so_sanh_ky và canh_bao_bien_lai trả số liệu đã tính → verified", async () => {
  const rpc = (fn: string) => {
    if (fn === "assistant_period_compare") {
      return Promise.resolve({
        ky_nay: { revenue: 7000000 },
        ky_truoc: { revenue: 5000000 },
        chenh_lech: { revenue_diff: 2000000, revenue_pct: 40 },
      });
    }
    if (fn === "menu_overview") {
      return Promise.resolve({
        low_margin_pct: 30,
        items: [{
          name: "Matcha",
          active: true,
          is_draft: false,
          sizes: [{ name: "M", active: true, price: 40000, cost: 32000, cost_known: true, has_recipe: true }],
        }],
      });
    }
    return Promise.resolve([]);
  };
  const { llm } = scripted([
    {
      kind: "tool_calls",
      calls: [
        { id: "s1", name: "so_sanh_ky", args: {} },
        { id: "m1", name: "canh_bao_bien_lai", args: {} },
      ],
    },
    final("Doanh thu tăng 2.000.000đ (40%), món Matcha biên lãi 20%.", {
      sources: ["tong_quan", "thuc_don"],
    }),
  ]);
  const r = await answerQuestion({
    messages: [{ role: "user", text: "so sánh tuần này và xem món lãi thấp" }],
    rpc,
    llm,
    now: NOW,
  });
  assert.equal(r.verified, true);
});

test("câu hỏi thiết kế Fore: được nêu số trong tài liệu sản phẩm; đã tra công cụ thì không", async () => {
  const ask: LlmMessage[] = [{ role: "user", text: "Ngưỡng cảnh báo lấy từ đâu?" }];
  const text = "Nguyên liệu quan trọng vàng từ 3%, đỏ từ 5%; ngày kinh doanh bắt đầu 06:00.";
  let s = scripted([final(text)]);
  let r = await answerQuestion({ messages: ask, rpc: wasteRpc, llm: s.llm, now: NOW });
  assert.equal(r.verified, true);

  s = scripted([call("c1", "hao_hut"), final("Quán có 3 lần hao hụt, ngưỡng đỏ 15%.")]);
  r = await answerQuestion({ messages: ask, rpc: wasteRpc, llm: s.llm, now: NOW });
  assert.equal(r.verified, false);
});

test("SYSTEM_PROMPT cho phép trả lời câu hỏi định vị và có phần suy luận", () => {
  for (const s of ["KiotViet", "Cách suy luận", "min_abs_qty", "Đếm mù", "51_concurrency"]) {
    assert.ok(SYSTEM_PROMPT.includes(s), `thiếu: ${s}`);
  }
});

test("SYSTEM_PROMPT bắt câu hỏi thiết kế trả lời chi tiết có Vì sao/Cơ chế/Ví dụ", () => {
  for (const s of ["Vì sao:", "Cơ chế:", "Ví dụ:", "Đánh đổi và giới hạn:", "180–350 từ"]) {
    assert.ok(SYSTEM_PROMPT.includes(s), `thiếu: ${s}`);
  }
});

test("hướng dẫn từng bước: giữ mã màn hợp lệ trong answer, thêm vào sources, bỏ mã lạ; số bước không bị chặn", async () => {
  const ask: LlmMessage[] = [{ role: "user", text: "cách sử dụng đối soát" }];
  const text = "Bước 1: Mở tab Đối soát. [[doi_soat]]\nBước 2: Xem kho. [[kho]]\nBước 3: Bấm nút lạ. [[man_la]]";
  const s = scripted([final(text)]);
  const r = await answerQuestion({ messages: ask, rpc: wasteRpc, llm: s.llm, now: NOW });
  assert.equal(r.verified, true);
  assert.ok(r.answer.includes("[[doi_soat]]") && r.answer.includes("[[kho]]"));
  assert.ok(!r.answer.includes("man_la"));
  const codes = r.sources.map((x) => x.code);
  assert.ok(codes.includes("doi_soat") && codes.includes("kho"));
});
