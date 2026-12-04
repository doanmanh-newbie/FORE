// Vòng lặp AI ↔ công cụ, không phụ thuộc nhà cung cấp: tối đa 6 lần gọi công cụ, gửi tối đa 10 tin,
// lọc nguồn, kiểm số trong câu trả lời và trong facts trước khi trả về app.
import { businessDate } from "./business_day.ts";
import { allowedNumbers, checkAnswer } from "./guard.ts";
import type { LlmMessage, LlmProvider } from "./llm/types.ts";
import { LlmUnavailableError, SOURCE_CODES } from "./llm/types.ts";
import { PRODUCT_KNOWLEDGE } from "./product_knowledge.ts";
import { systemPrompt, WHY_DISCLAIMER } from "./prompt.ts";
import { type Rpc, errorCode, runTool, type SourceCode, TOOL_SPECS } from "./tools.ts";

export const MAX_TOOL_CALLS = 6;
/** Mã màn đặt cuối một bước hướng dẫn, ví dụ "[[doi_soat]]". */
export const STEP_MARKER_RE = /\[\[\s*([a-z_]+)\s*\]\]/g;
export const MAX_HISTORY = 10;
export const UNSURE_TEXT = "Mình chưa chắc con số này, bạn mở màn nguồn để xem.";
export const TOO_MANY_TOOLS_TEXT = "Câu hỏi này cần tra quá nhiều dữ liệu, bạn hỏi cụ thể hơn nhé.";

export const SOURCE_LABELS: Record<SourceCode, string> = {
  tong_quan: "Tổng quan",
  doi_soat: "Đối soát",
  thuc_don: "Thực đơn",
  kho: "Kho",
  kho_hao_hut: "Kho → Hao hụt",
  kho_nguyen_lieu: "Kho → Nguyên liệu",
  kho_tuan: "Kho → Một tuần yên tâm",
  nhan_vien: "Thêm → Nhân viên",
  nhat_ky: "Cài đặt → Nhật ký",
};

export interface AssistantResponse {
  answer: string;
  sources: { code: SourceCode; label: string; target?: string }[];
  facts: { label: string; value: string }[];
  verified: boolean;
}

function extractTargets(
  toolName: string,
  args: Record<string, unknown>,
  data: unknown,
  targets: Partial<Record<SourceCode, string>>,
) {
  if (toolName === "chi_tiet_doi_soat" && typeof args.shift_id === "string" && args.shift_id) {
    targets.doi_soat = args.shift_id;
  } else if (toolName === "kho_va_nguyen_lieu" && typeof args.tu_khoa === "string" && args.tu_khoa.trim()) {
    targets.kho_nguyen_lieu = args.tu_khoa.trim();
  } else if (toolName === "danh_sach_ca" && data && typeof data === "object") {
    const items = (data as { items?: unknown[] }).items;
    if (Array.isArray(items)) {
      const pending = items.find((it) => {
        const row = it as { review?: { handled?: unknown }; report?: { overall?: unknown } };
        return row?.review?.handled !== true && row?.report?.overall !== "ok";
      }) as { shift?: { shift_id?: unknown } } | undefined;
      const sid = pending?.shift?.shift_id;
      if (typeof sid === "string" && sid && !targets.doi_soat) targets.doi_soat = sid;
    }
  } else if (toolName === "ra_soat_hom_nay" && data && typeof data === "object") {
    const d = data as {
      ca_can_xu_ly?: { items?: unknown[] };
      nguyen_lieu?: { sap_het?: unknown[] };
    };
    const items = d.ca_can_xu_ly?.items;
    if (Array.isArray(items)) {
      const pending = items.find((it) => {
        const row = it as { review?: { handled?: unknown } };
        return row?.review?.handled !== true;
      }) as { shift?: { shift_id?: unknown } } | undefined;
      const sid = pending?.shift?.shift_id;
      if (typeof sid === "string" && sid && !targets.doi_soat) targets.doi_soat = sid;
    }
    const low = d.nguyen_lieu?.sap_het;
    if (Array.isArray(low) && low.length > 0) {
      const first = (low[0] as { name?: unknown })?.name;
      if (typeof first === "string" && first && !targets.kho_nguyen_lieu) {
        targets.kho_nguyen_lieu = first;
      }
    }
  }
}

const isSource = (v: unknown): v is SourceCode =>
  typeof v === "string" && (SOURCE_CODES as readonly string[]).includes(v);

export async function answerQuestion(input: {
  messages: LlmMessage[];
  rpc: Rpc;
  llm: LlmProvider;
  now: Date;
}): Promise<AssistantResponse> {
  const { rpc, llm, now } = input;
  const today = businessDate(now);
  const system = systemPrompt(today);
  const convo: LlmMessage[] = input.messages.slice(-MAX_HISTORY);
  // Lịch sử gửi cho model phải bắt đầu bằng câu của người dùng.
  while (convo.length > 0 && convo[0].role !== "user") convo.shift();
  const question = [...convo].reverse().find((m) => m.role === "user");
  const questionText = question && "text" in question ? question.text : "";

  const results = new Map<string, unknown>(); // tool_call_id → du_lieu
  const used: SourceCode[] = [];
  const targets: Partial<Record<SourceCode, string>> = {};
  let calls = 0;

  const sourcesOf = (fromModel: unknown): AssistantResponse["sources"] => {
    const codes = [...(Array.isArray(fromModel) ? fromModel.filter(isSource) : []), ...used];
    return [...new Set(codes)].map((code) => ({
      code,
      label: SOURCE_LABELS[code],
      ...(targets[code] ? { target: targets[code] } : {}),
    }));
  };

  while (true) {
    const step = await llm.next(system, convo, TOOL_SPECS);
    if (step.kind === "tool_calls") {
      if (calls + step.calls.length > MAX_TOOL_CALLS) {
        return { answer: TOO_MANY_TOOLS_TEXT, sources: sourcesOf([]), facts: [], verified: true };
      }
      for (const c of step.calls) {
        calls++;
        convo.push({ role: "tool_call", id: c.id, name: c.name, args: c.args ?? {} });
        let result: unknown;
        try {
          const out = await runTool(c.name, c.args ?? {}, rpc, now);
          results.set(c.id, out.du_lieu);
          if (!used.includes(out.source)) used.push(out.source);
          extractTargets(c.name, c.args ?? {}, out.du_lieu, targets);
          // Kèm tool_call_id để model trỏ facts về đúng lần gọi (Gemini không tự trả id).
          result = { tool_call_id: c.id, ...out };
        } catch (e) {
          result = { tool_call_id: c.id, error: errorCode(e) };
        }
        convo.push({ role: "tool_result", id: c.id, name: c.name, result });
      }
      continue;
    }

    const json = step.json as { answer?: unknown; sources?: unknown; facts?: unknown } | null;
    if (!json || typeof json.answer !== "string" || json.answer.trim() === "") {
      throw new LlmUnavailableError("AI_BAD_RESPONSE");
    }
    // Mã màn gắn theo từng bước: "[[doi_soat]]". Mã lạ bị xóa; mã hợp lệ cũng được đưa vào sources
    // để app có nhãn và target cho nút "Mở" đặt ngay tại bước đó.
    const inlineCodes: SourceCode[] = [];
    const answer = json.answer.trim().replace(STEP_MARKER_RE, (_m, code: string) => {
      if (!isSource(code)) return "";
      if (!inlineCodes.includes(code)) inlineCodes.push(code);
      return `[[${code}]]`;
    }).replace(/[ \t]+\n/g, "\n").trim();
    // Câu hỏi về thiết kế Fore (không tra dữ liệu quán): cho phép số trong tài liệu sản phẩm
    // (ngưỡng 3%/5%, 06:00, ví dụ minh họa). Đã tra dữ liệu quán thì chỉ số từ công cụ mới hợp lệ.
    const numberSources = results.size === 0 ? [today, PRODUCT_KNOWLEDGE] : [...results.values(), today];
    const allowed = allowedNumbers(numberSources, questionText);
    const sources = sourcesOf([...(Array.isArray(json.sources) ? json.sources : []), ...inlineCodes]);

    const facts = (Array.isArray(json.facts) ? json.facts : [])
      .filter((f): f is { label: string; value: string; tool_call_id: string } =>
        !!f && typeof f.label === "string" && typeof f.value === "string" && typeof f.tool_call_id === "string")
      .filter((f) => results.has(f.tool_call_id) && checkAnswer(f.value, allowed).ok)
      .map((f) => ({ label: f.label, value: f.value }));

    // Số thứ tự "Bước 2" và mã màn không phải số liệu của quán nên bỏ qua khi kiểm số.
    const checked = answer.split(WHY_DISCLAIMER).join(" ")
      .replace(STEP_MARKER_RE, " ")
      .replace(/Bước\s+\d+/giu, "Bước");
    if (!checkAnswer(checked, allowed).ok) {
      return { answer: UNSURE_TEXT, sources, facts: [], verified: false };
    }
    return { answer, sources, facts, verified: true };
  }
}
