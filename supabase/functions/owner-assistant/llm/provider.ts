// Chọn nhà cung cấp AI theo secret AI_PROVIDER (gemini | claude).
// Bản Claude nạp lười (dynamic import) để môi trường không có npm:@anthropic-ai/sdk vẫn chạy được Gemini.
import type { ToolSpec } from "../tools.ts";
import { GeminiProvider } from "./gemini.ts";
import type { LlmEnv, LlmMessage, LlmProvider, LlmStep } from "./types.ts";

class LazyClaudeProvider implements LlmProvider {
  private inner?: Promise<LlmProvider>;
  private readonly env: LlmEnv;
  constructor(env: LlmEnv) {
    this.env = env;
  }

  next(system: string, messages: LlmMessage[], tools: ToolSpec[]): Promise<LlmStep> {
    this.inner ??= import("./claude.ts").then((m) => new m.ClaudeProvider(this.env));
    return this.inner.then((p) => p.next(system, messages, tools));
  }
}

export function createProvider(env: LlmEnv, fetchFn?: typeof fetch): LlmProvider {
  const provider = (env.AI_PROVIDER ?? "gemini").trim().toLowerCase();
  if (provider === "gemini") return new GeminiProvider(env, fetchFn);
  if (provider === "claude") return new LazyClaudeProvider(env);
  throw new Error("AI_PROVIDER_INVALID");
}
