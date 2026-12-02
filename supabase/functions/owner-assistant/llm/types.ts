// Giao diện chung cho nhà cung cấp AI. Vòng lặp công cụ, kiểm số, quyền và nguồn nằm ngoài lớp này,
// nên đổi Gemini ↔ Claude chỉ là đổi secret AI_PROVIDER / AI_MODEL.
import type { JsonSchema, ToolSpec } from "../tools.ts";

export type LlmMessage =
  | { role: "user" | "assistant"; text: string }
  | { role: "tool_call"; id: string; name: string; args: Record<string, unknown> }
  | { role: "tool_result"; id: string; name: string; result: unknown };

export type LlmStep =
  | { kind: "tool_calls"; calls: { id: string; name: string; args: Record<string, unknown> }[] }
  | { kind: "final"; json: unknown };

export interface LlmProvider {
  next(system: string, messages: LlmMessage[], tools: ToolSpec[]): Promise<LlmStep>;
}

export interface LlmEnv {
  AI_PROVIDER?: string;
  AI_MODEL?: string;
  GEMINI_API_KEY?: string;
  ANTHROPIC_API_KEY?: string;
}

/** Nhà cung cấp báo hết lượt (429 / hết quota gói free). */
export class LlmBusyError extends Error {
  constructor(message = "AI_BUSY") {
    super(message);
    this.name = "LlmBusyError";
  }
}

/** Mạng lỗi, 5xx, khóa sai, hết tiền, phản hồi hỏng. */
export class LlmUnavailableError extends Error {
  constructor(message = "AI_UNAVAILABLE") {
    super(message);
    this.name = "LlmUnavailableError";
  }
}

export const SOURCE_CODES = [
  "tong_quan", "doi_soat", "thuc_don", "kho", "kho_hao_hut",
  "kho_nguyen_lieu", "kho_tuan", "nhan_vien", "nhat_ky",
] as const;

/** Câu trả lời cuối có cấu trúc: {answer, sources: [mã màn], facts: [{label, value, tool_call_id}]}. */
export const FINAL_SCHEMA: JsonSchema = {
  type: "object",
  properties: {
    answer: { type: "string" },
    sources: { type: "array", items: { type: "string", enum: [...SOURCE_CODES] } },
    facts: {
      type: "array",
      items: {
        type: "object",
        properties: {
          label: { type: "string" },
          value: { type: "string" },
          tool_call_id: { type: "string" },
        },
        required: ["label", "value", "tool_call_id"],
        additionalProperties: false,
      },
    },
  },
  required: ["answer", "sources", "facts"],
  additionalProperties: false,
};
