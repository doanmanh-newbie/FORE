// Gemini qua REST generateContent (function calling). Dùng cho demo với gói free, chỉ quán [DEMO].
// Lượt có câu trả lời chữ: nếu chữ chưa là JSON hợp lệ thì gọi thêm một lần không kèm công cụ,
// ép JSON theo FINAL_SCHEMA (responseMimeType + responseJsonSchema).
import type { ToolSpec } from "../tools.ts";
import {
  FINAL_SCHEMA,
  type LlmEnv,
  type LlmMessage,
  type LlmProvider,
  type LlmStep,
  LlmBusyError,
  LlmUnavailableError,
} from "./types.ts";

const BASE = "https://generativelanguage.googleapis.com/v1beta/models";
export const DEFAULT_GEMINI_MODEL = "gemini-flash-latest";

type Part = Record<string, unknown>;
type Content = { role: "user" | "model"; parts: Part[] };

const RETRY_503 = 1;

export class GeminiProvider implements LlmProvider {
  private readonly model: string;
  private readonly apiKey: string;
  private readonly fetchFn: typeof fetch;
  private readonly retryDelayMs: number;
  // Gemini 3 trả thoughtSignature kèm functionCall và yêu cầu gửi lại nguyên phần đó.
  private readonly rawCalls = new Map<string, Part>();
  private seq = 0;

  constructor(env: LlmEnv, fetchFn: typeof fetch = fetch, retryDelayMs = 800) {
    this.retryDelayMs = retryDelayMs;
    this.model = env.AI_MODEL?.trim() || DEFAULT_GEMINI_MODEL;
    this.apiKey = env.GEMINI_API_KEY ?? "";
    this.fetchFn = fetchFn;
  }

  async next(system: string, messages: LlmMessage[], tools: ToolSpec[]): Promise<LlmStep> {
    const contents = this.toContents(messages);
    const first = await this.call({
      systemInstruction: { parts: [{ text: system }] },
      contents,
      tools: [{
        // Gemini từ chối OBJECT có properties rỗng: công cụ không tham số thì bỏ hẳn parameters.
        functionDeclarations: tools.map((t) => ({
          name: t.name,
          description: t.description,
          ...(hasProperties(t.parameters) ? { parameters: t.parameters } : {}),
        })),
      }],
      generationConfig: { temperature: 0 },
    });
    const parts = first.parts;
    const calls = parts.filter((p) => p.functionCall);
    if (calls.length > 0) {
      return {
        kind: "tool_calls",
        calls: calls.map((p) => {
          const fc = p.functionCall as { name?: string; args?: Record<string, unknown>; id?: string };
          const id = fc.id || `g${++this.seq}`;
          this.rawCalls.set(id, p);
          return { id, name: String(fc.name ?? ""), args: fc.args ?? {} };
        }),
      };
    }

    const text = textOf(parts);
    const parsed = tryJson(text);
    if (parsed !== undefined) return { kind: "final", json: parsed };

    // Ép JSON ở lượt cuối (không kèm công cụ).
    const second = await this.call({
      systemInstruction: { parts: [{ text: system }] },
      contents: [...contents, { role: "model", parts: [{ text }] }, {
        role: "user",
        parts: [{ text: "Trả lại đúng câu trả lời trên dưới dạng JSON theo schema." }],
      }],
      generationConfig: {
        temperature: 0,
        responseMimeType: "application/json",
        responseJsonSchema: FINAL_SCHEMA,
      },
    });
    const json = tryJson(textOf(second.parts));
    if (json === undefined) throw new LlmUnavailableError("AI_BAD_RESPONSE");
    return { kind: "final", json };
  }

  private toContents(messages: LlmMessage[]): Content[] {
    const out: Content[] = [];
    const push = (role: Content["role"], part: Part) => {
      const last = out[out.length - 1];
      if (last && last.role === role) last.parts.push(part);
      else out.push({ role, parts: [part] });
    };
    for (const m of messages) {
      if (m.role === "user") push("user", { text: m.text });
      else if (m.role === "assistant") push("model", { text: m.text });
      else if (m.role === "tool_call") {
        push("model", this.rawCalls.get(m.id) ?? { functionCall: { name: m.name, args: m.args } });
      } else if (m.role === "tool_result") {
        const fromRaw = (this.rawCalls.get(m.id)?.functionCall as { id?: string } | undefined)?.id;
        push("user", {
          functionResponse: {
            name: m.name,
            ...(fromRaw ? { id: fromRaw } : {}),
            response: { result: m.result },
          },
        });
      }
    }
    return out;
  }

  private async call(body: unknown): Promise<{ parts: Part[] }> {
    let res: Response | undefined;
    for (let attempt = 0; attempt <= RETRY_503; attempt++) {
      try {
        const started = Date.now();
        res = await this.fetchFn(`${BASE}/${encodeURIComponent(this.model)}:generateContent`, {
          method: "POST",
          headers: { "content-type": "application/json", "x-goog-api-key": this.apiKey },
          body: JSON.stringify(body),
        });
        console.log(`gemini ${this.model} ${res.status} ${Date.now() - started}ms`);
      } catch {
        throw new LlmUnavailableError("AI_NETWORK");
      }
      if (!res.ok) await logGeminiError(res, this.model, attempt);
      // 503 = Gemini quá tải tạm thời: thử lại một lần rồi mới báo "đang bận".
      if (res.status !== 503) break;
      if (attempt < RETRY_503) await new Promise((r) => setTimeout(r, this.retryDelayMs));
    }
    if (!res) throw new LlmUnavailableError("AI_NETWORK");
    if (res.status === 429 || res.status === 503) throw new LlmBusyError();
    if (!res.ok) throw new LlmUnavailableError(`AI_HTTP_${res.status}`);
    let data: { candidates?: { content?: { parts?: Part[] } }[] };
    try {
      data = await res.json();
    } catch {
      throw new LlmUnavailableError("AI_BAD_RESPONSE");
    }
    const parts = data.candidates?.[0]?.content?.parts;
    if (!Array.isArray(parts)) throw new LlmUnavailableError("AI_BAD_RESPONSE");
    return { parts };
  }
}

function hasProperties(schema: Record<string, unknown>): boolean {
  const props = schema.properties;
  return !!props && typeof props === "object" && Object.keys(props).length > 0;
}

function textOf(parts: Part[]): string {
  return parts
    .filter((p) => typeof p.text === "string" && !p.thought)
    .map((p) => p.text as string)
    .join("")
    .trim();
}

function tryJson(text: string): unknown {
  const cleaned = text.replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  if (!cleaned.startsWith("{")) return undefined;
  try {
    const v = JSON.parse(cleaned);
    return v && typeof v === "object" && typeof (v as { answer?: unknown }).answer === "string" ? v : undefined;
  } catch {
    return undefined;
  }
}

// Ghi lý do lỗi Google trả về (không có khóa) để chẩn đoán trên Supabase Logs.
async function logGeminiError(res: Response, model: string, attempt: number): Promise<void> {
  try {
    const text = await res.clone().text();
    console.error(`gemini ${model} HTTP ${res.status} lần ${attempt + 1}: ${text.slice(0, 400)}`);
  } catch {
    console.error(`gemini ${model} HTTP ${res.status} lần ${attempt + 1}`);
  }
}
