// Test bản cài Gemini (REST) với fetch giả:
//   node --test supabase/functions/owner-assistant/llm/gemini_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { TOOL_SPECS } from "../tools.ts";
import { GeminiProvider } from "./gemini.ts";
import { createProvider } from "./provider.ts";
import { LlmBusyError, LlmUnavailableError } from "./types.ts";

const ENV = { AI_PROVIDER: "gemini", AI_MODEL: "gemini-test-flash", GEMINI_API_KEY: "khoa-thu" };

function fakeFetch(responses: { status: number; body: unknown }[]) {
  const requests: { url: string; init: RequestInit }[] = [];
  const fn = (url: string | URL | Request, init?: RequestInit) => {
    requests.push({ url: String(url), init: init ?? {} });
    const r = responses.shift() ?? { status: 500, body: {} };
    return Promise.resolve(new Response(JSON.stringify(r.body), { status: r.status }));
  };
  return { fn: fn as typeof fetch, requests };
}

const textReply = (text: string) => ({
  status: 200,
  body: { candidates: [{ content: { role: "model", parts: [{ text }] } }] },
});

test("functionCall → tool_calls đúng tên và args; request đúng khóa, model, tools, temperature 0", async () => {
  const { fn, requests } = fakeFetch([{
    status: 200,
    body: {
      candidates: [{
        content: { role: "model", parts: [{ functionCall: { name: "hao_hut", args: { tu: "2026-12-02" } } }] },
      }],
    },
  }]);
  const llm = createProvider(ENV, fn);
  const step = await llm.next("hệ thống", [{ role: "user", text: "hao hụt?" }], TOOL_SPECS);
  assert.equal(step.kind, "tool_calls");
  if (step.kind !== "tool_calls") return;
  assert.equal(step.calls[0].name, "hao_hut");
  assert.deepEqual(step.calls[0].args, { tu: "2026-12-02" });
  assert.ok(step.calls[0].id);

  const req = requests[0];
  assert.ok(req.url.includes("gemini-test-flash"));
  assert.equal(new Headers(req.init.headers).get("x-goog-api-key"), "khoa-thu");
  const body = JSON.parse(String(req.init.body));
  assert.equal(body.tools[0].functionDeclarations.length, TOOL_SPECS.length);
  assert.equal(body.generationConfig.temperature, 0);
});

test("text JSON hợp lệ → final", async () => {
  const final = { answer: "Hôm nay 412.000đ", sources: ["kho_hao_hut"], facts: [] };
  const { fn } = fakeFetch([textReply(JSON.stringify(final))]);
  const step = await new GeminiProvider(ENV, fn).next("s", [{ role: "user", text: "?" }], TOOL_SPECS);
  assert.deepEqual(step, { kind: "final", json: final });
});

test("429 → LlmBusyError; 500 → LlmUnavailableError", async () => {
  await assert.rejects(
    new GeminiProvider(ENV, fakeFetch([{ status: 429, body: {} }]).fn).next("s", [{ role: "user", text: "?" }], TOOL_SPECS),
    LlmBusyError,
  );
  await assert.rejects(
    new GeminiProvider(ENV, fakeFetch([{ status: 500, body: {} }]).fn).next("s", [{ role: "user", text: "?" }], TOOL_SPECS),
    LlmUnavailableError,
  );
});

test("createProvider chọn theo AI_PROVIDER", () => {
  const claude = createProvider({ AI_PROVIDER: "claude", ANTHROPIC_API_KEY: "x" });
  assert.ok(!(claude instanceof GeminiProvider));
  assert.throws(() => createProvider({ AI_PROVIDER: "openai" }), { message: "AI_PROVIDER_INVALID" });
});

test("công cụ không tham số → khai báo không có parameters", async () => {
  const { fn, requests } = fakeFetch([textReply(JSON.stringify({ answer: "x", sources: [], facts: [] }))]);
  await new GeminiProvider(ENV, fn).next("s", [{ role: "user", text: "?" }], TOOL_SPECS);
  const decls = JSON.parse(String(requests[0].init.body)).tools[0].functionDeclarations;
  const thucDon = decls.find((d: { name: string }) => d.name === "thuc_don");
  assert.equal("parameters" in thucDon, false);
});

test("503 → thử lại một lần rồi thành công; 503 hai lần → LlmBusyError", async () => {
  const ok = fakeFetch([{ status: 503, body: {} }, textReply('{"answer":"ổn","sources":[],"facts":[]}')]);
  const step = await new GeminiProvider(ENV, ok.fn, 0).next("s", [{ role: "user", text: "?" }], TOOL_SPECS);
  assert.equal(step.kind, "final");
  assert.equal(ok.requests.length, 2);
  const bad = fakeFetch([{ status: 503, body: {} }, { status: 503, body: {} }]);
  await assert.rejects(
    new GeminiProvider(ENV, bad.fn, 0).next("s", [{ role: "user", text: "?" }], TOOL_SPECS),
    LlmBusyError,
  );
  assert.equal(bad.requests.length, 2);
});

test("Gemini treo → hết giờ, thử lại một lần rồi LlmBusyError (không để Supabase cắt hàm)", async () => {
  let calls = 0;
  const hang = ((_url: string | URL | Request, init?: RequestInit) => {
    calls++;
    return new Promise<Response>((_, reject) => {
      init?.signal?.addEventListener("abort", () => reject(init.signal!.reason));
    });
  }) as typeof fetch;
  await assert.rejects(
    new GeminiProvider(ENV, hang, 0, { callTimeoutMs: 50, budgetMs: 10_000 })
      .next("s", [{ role: "user", text: "?" }], TOOL_SPECS),
    LlmBusyError,
  );
  assert.equal(calls, 2);
});
