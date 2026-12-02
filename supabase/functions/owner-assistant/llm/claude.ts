// Claude qua @anthropic-ai/sdk (Messages API + tool use). Dùng khi có quán thật:
//   supabase secrets set AI_PROVIDER=claude AI_MODEL=claude-haiku-5-5 ANTHROPIC_API_KEY=...
// Effort low; cache prompt hệ thống + danh sách công cụ; câu trả lời cuối ép JSON theo FINAL_SCHEMA.
import Anthropic from "npm:@anthropic-ai/sdk";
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

export const DEFAULT_CLAUDE_MODEL = "claude-haiku-5-5";

export class ClaudeProvider implements LlmProvider {
  private readonly client: Anthropic;
  private readonly model: string;

  constructor(env: LlmEnv) {
    this.client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });
    this.model = env.AI_MODEL?.trim() || DEFAULT_CLAUDE_MODEL;
  }

  async next(system: string, messages: LlmMessage[], tools: ToolSpec[]): Promise<LlmStep> {
    const apiTools: Anthropic.Tool[] = tools.map((t, i) => ({
      name: t.name,
      description: t.description,
      input_schema: t.parameters as Anthropic.Tool.InputSchema,
      ...(i === tools.length - 1 ? { cache_control: { type: "ephemeral" as const } } : {}),
    }));

    let response: Anthropic.Message;
    try {
      response = await this.client.messages.create({
        model: this.model,
        max_tokens: 4096,
        system: [{ type: "text", text: system, cache_control: { type: "ephemeral" } }],
        tools: apiTools,
        messages: toMessages(messages),
        output_config: {
          effort: "low",
          format: { type: "json_schema", schema: FINAL_SCHEMA },
        },
      });
    } catch (error) {
      if (error instanceof Anthropic.RateLimitError) throw new LlmBusyError();
      if (error instanceof Anthropic.APIError) throw new LlmUnavailableError(`AI_HTTP_${error.status ?? 0}`);
      throw new LlmUnavailableError("AI_NETWORK");
    }

    if (response.stop_reason === "refusal") throw new LlmUnavailableError("AI_REFUSAL");

    const toolUses = response.content.filter((b): b is Anthropic.ToolUseBlock => b.type === "tool_use");
    if (toolUses.length > 0) {
      return {
        kind: "tool_calls",
        calls: toolUses.map((b) => ({ id: b.id, name: b.name, args: (b.input ?? {}) as Record<string, unknown> })),
      };
    }

    const text = response.content
      .filter((b): b is Anthropic.TextBlock => b.type === "text")
      .map((b) => b.text)
      .join("");
    try {
      return { kind: "final", json: JSON.parse(text) };
    } catch {
      throw new LlmUnavailableError("AI_BAD_RESPONSE");
    }
  }
}

/** Đổi lịch sử chung sang MessageParam: tool_call liền nhau gộp vào một lượt assistant, tool_result vào một lượt user. */
function toMessages(messages: LlmMessage[]): Anthropic.MessageParam[] {
  const out: Anthropic.MessageParam[] = [];
  const push = (role: "user" | "assistant", block: Anthropic.ContentBlockParam) => {
    const last = out[out.length - 1];
    if (last && last.role === role && Array.isArray(last.content)) last.content.push(block);
    else out.push({ role, content: [block] });
  };
  for (const m of messages) {
    if (m.role === "user") push("user", { type: "text", text: m.text });
    else if (m.role === "assistant") push("assistant", { type: "text", text: m.text });
    else if (m.role === "tool_call") push("assistant", { type: "tool_use", id: m.id, name: m.name, input: m.args });
    else if (m.role === "tool_result") push("user", { type: "tool_result", tool_use_id: m.id, content: JSON.stringify(m.result) });
  }
  return out;
}
