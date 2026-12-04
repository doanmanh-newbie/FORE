// =====================================================================================
// Edge Function: owner-assistant — trợ lý "Hỏi Fore" cho CHỦ QUÁN (chỉ đọc).
//
// Luồng: app gọi supabase.functions.invoke('owner-assistant', {messages}) kèm JWT của chủ quán ->
// function tạo Supabase client bằng CHÍNH JWT đó (không dùng service_role) -> assistant_take_quota()
// (chỉ chủ, giới hạn câu/quán/ngày) -> vòng lặp AI ↔ công cụ chỉ đọc (gọi RPC có sẵn) ->
// kiểm số -> trả {answer, sources, facts, verified}.
//
// 1) Secrets (KHÔNG commit khóa vào repo, không đưa vào Flutter):
//      supabase secrets set AI_PROVIDER=gemini AI_MODEL=<bản Flash còn gói free> GEMINI_API_KEY=<khóa>
//    Khi có quán thật đổi sang Claude:
//      supabase secrets set AI_PROVIDER=claude AI_MODEL=claude-haiku-5-5 ANTHROPIC_API_KEY=<khóa>
//    - Gemini gói free có thể dùng dữ liệu gửi lên để cải thiện sản phẩm: CHỈ dùng với quán [DEMO].
//    - SUPABASE_URL, SUPABASE_ANON_KEY: Supabase tự cấp cho Edge Function.
//    - Giới hạn câu hỏi/quán/ngày: app_config 'assistant_daily_limit' (mặc định 50).
//
// 2) Deploy (GIỮ kiểm tra JWT mặc định):
//      supabase functions deploy owner-assistant
//
// 3) Thử cục bộ (file env cục bộ, không commit):
//      supabase functions serve owner-assistant --env-file <đường dẫn file env>
//      curl -X POST http://localhost:54321/functions/v1/owner-assistant \
//        -H "Authorization: Bearer <JWT chủ quán>" -H "content-type: application/json" \
//        -d '{"messages":[{"role":"user","text":"Hôm nay hao hụt bao nhiêu?"}]}'
//
// Lỗi: OWNER_ONLY 403 · VIP_REQUIRED 403 · QUOTA_EXCEEDED 429 · AI_BUSY 503 · AI_UNAVAILABLE 503 · BAD_REQUEST 400.
// Không log nội dung câu hỏi/câu trả lời.
// =====================================================================================

import { createClient } from "jsr:@supabase/supabase-js@2";
import { createProvider } from "./llm/provider.ts";
import { LlmBusyError, type LlmMessage } from "./llm/types.ts";
import { ocrInvoice, parseOcrRequest, type OcrRequest } from "./ocr.ts";
import { answerQuestion } from "./orchestrator.ts";

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "content-type": "application/json" } });

const fail = (status: number, error: string) => json(status, { error });

const MAX_ASSISTANT_CHARS = 3000;

/** Body hợp lệ: messages 1..50, role user|assistant, câu hỏi 1..1000 ký tự (câu trả lời cũ cắt còn 3000), tin cuối là user. */
function parseMessages(body: unknown): LlmMessage[] | null {
  const raw = (body as { messages?: unknown } | null)?.messages;
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > 50) return null;
  const out: LlmMessage[] = [];
  for (const m of raw) {
    const role = (m as { role?: unknown })?.role;
    const text = (m as { text?: unknown })?.text;
    if ((role !== "user" && role !== "assistant") || typeof text !== "string") return null;
    let t = text.trim();
    if (t.length < 1) return null;
    // Câu hỏi của người dùng tối đa 1000 ký tự; câu trả lời cũ của trợ lý (hướng dẫn chi tiết) có thể dài
    // hơn nên chỉ cắt bớt để giữ ngữ cảnh, không từ chối cả lượt hỏi.
    if (role === "user" && t.length > 1000) return null;
    if (role === "assistant" && t.length > MAX_ASSISTANT_CHARS) t = t.slice(0, MAX_ASSISTANT_CHARS);
    out.push({ role, text: t });
  }
  return out[out.length - 1].role === "user" ? out : null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return fail(400, "BAD_REQUEST");

  const authorization = req.headers.get("authorization");
  if (!authorization) return fail(403, "OWNER_ONLY");

  let rawBody: unknown;
  try {
    rawBody = await req.json();
  } catch {
    return fail(400, "BAD_REQUEST");
  }
  const isOcr = Boolean(rawBody && typeof rawBody === "object" && (rawBody as { mode?: unknown }).mode === "ocr_invoice");
  const ocrReq: OcrRequest | null = isOcr ? parseOcrRequest(rawBody) : null;
  const messages: LlmMessage[] | null = isOcr ? null : parseMessages(rawBody);
  if (isOcr ? !ocrReq : !messages) return fail(400, "BAD_REQUEST");

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const rpc = async (fn: string, args?: Record<string, unknown>) => {
    const { data, error } = await db.rpc(fn, args ?? {});
    if (error) throw new Error(error.message);
    return data;
  };

  // Quyền + lượt hỏi: database quyết (app_is_owner), trước khi tốn lượt AI.
  let quota: { allowed?: boolean } | null;
  try {
    quota = (await rpc("assistant_take_quota")) as { allowed?: boolean } | null;
  } catch (e) {
    const code = (e as Error).message;
    if (code === "VIP_REQUIRED") return fail(403, "VIP_REQUIRED");
    if (code === "OWNER_ONLY" || code === "NOT_LOGGED_IN") return fail(403, "OWNER_ONLY");
    console.error("owner-assistant quota", code);
    return fail(503, "AI_UNAVAILABLE");
  }
  if (!quota?.allowed) return fail(429, "QUOTA_EXCEEDED");

  const env = {
    AI_PROVIDER: Deno.env.get("AI_PROVIDER"),
    AI_MODEL: Deno.env.get("AI_MODEL"),
    GEMINI_API_KEY: Deno.env.get("GEMINI_API_KEY"),
    ANTHROPIC_API_KEY: Deno.env.get("ANTHROPIC_API_KEY"),
  };

  try {
    if (ocrReq) {
      const result = await ocrInvoice({ req: ocrReq, env });
      return json(200, result);
    }
    const llm = createProvider(env);
    const result = await answerQuestion({ messages: messages!, rpc, llm, now: new Date() });
    return json(200, result);
  } catch (e) {
    if (e instanceof LlmBusyError) return fail(503, "AI_BUSY");
    console.error("owner-assistant", (e as Error).name, (e as Error).message);
    return fail(503, "AI_UNAVAILABLE");
  }
});
