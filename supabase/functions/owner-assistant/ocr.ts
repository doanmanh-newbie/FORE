// Đọc ảnh hóa đơn nhập kho bằng Gemini multimodal (trả phiếu nháp để chủ kiểm tra, KHÔNG tự ghi vào kho).
import { DEFAULT_GEMINI_MODEL } from "./llm/gemini.ts";
import { LlmBusyError, LlmUnavailableError, type LlmEnv } from "./llm/types.ts";

const BASE = "https://generativelanguage.googleapis.com/v1beta/models";
const MAX_BASE64_LEN = 6_000_000;
const ALLOWED_MIME = new Set(["image/jpeg", "image/png", "image/webp"]);

export interface OcrIngredientHint {
  id: string;
  name: string;
  unit: string;
}

export interface OcrRequest {
  imageBase64: string;
  mimeType: string;
  ingredients: OcrIngredientHint[];
}

export interface OcrLine {
  raw_name: string;
  ingredient_id: string | null;
  qty: number;
  unit_price: number | null;
  unit: string | null;
}

export interface OcrResult {
  supplier_name: string | null;
  note: string | null;
  shipping_fee: number;
  lines: OcrLine[];
}

const OCR_SCHEMA = {
  type: "object",
  properties: {
    supplier_name: { type: "string", nullable: true },
    note: { type: "string", nullable: true },
    shipping_fee: { type: "integer" },
    lines: {
      type: "array",
      items: {
        type: "object",
        properties: {
          raw_name: { type: "string" },
          ingredient_id: { type: "string", nullable: true },
          qty: { type: "integer" },
          unit_price: { type: "integer", nullable: true },
          unit: { type: "string", nullable: true },
        },
        required: ["raw_name", "ingredient_id", "qty", "unit_price", "unit"],
        additionalProperties: false,
      },
    },
  },
  required: ["supplier_name", "note", "shipping_fee", "lines"],
  additionalProperties: false,
};

export function parseOcrRequest(body: unknown): OcrRequest | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  if (b.mode !== "ocr_invoice") return null;
  if (typeof b.image_base64 !== "string") return null;
  const imageBase64 = b.image_base64.trim();
  if (!imageBase64 || imageBase64.length > MAX_BASE64_LEN) return null;

  const rawMime = typeof b.mime_type === "string" ? b.mime_type.trim().toLowerCase() : "image/jpeg";
  const mimeType = rawMime === "image/jpg" ? "image/jpeg" : rawMime;
  if (!ALLOWED_MIME.has(mimeType)) return null;

  const ingredients: OcrIngredientHint[] = [];
  if (Array.isArray(b.ingredients)) {
    for (const row of b.ingredients.slice(0, 200)) {
      if (!row || typeof row !== "object") continue;
      const r = row as Record<string, unknown>;
      if (typeof r.id === "string" && typeof r.name === "string") {
        ingredients.push({
          id: r.id.slice(0, 64),
          name: r.name.slice(0, 120),
          unit: typeof r.unit === "string" ? r.unit.slice(0, 32) : "",
        });
      }
    }
  }
  return { imageBase64, mimeType, ingredients };
}

export async function ocrInvoice(input: {
  req: OcrRequest;
  env: LlmEnv;
  fetchFn?: typeof fetch;
}): Promise<OcrResult> {
  const { req, env } = input;
  const fetchFn = input.fetchFn ?? fetch;
  const model = env.AI_MODEL?.trim() || DEFAULT_GEMINI_MODEL;
  const apiKey = env.GEMINI_API_KEY ?? "";
  if (!apiKey) throw new LlmUnavailableError("AI_UNAVAILABLE");

  const hints = req.ingredients.length > 0
    ? `Danh sách nguyên liệu hiện có trong kho (id | tên | đơn vị):\n${req.ingredients.map((i) => `- ${i.id} | ${i.name} | ${i.unit}`).join("\n")}`
    : "Chưa có danh sách nguyên liệu gợi ý.";

  const prompt = `Bạn là trợ lý bóc tách hóa đơn nhập hàng cho quán đồ uống tại Việt Nam.
Hãy đọc ảnh hóa đơn/phiếu giao hàng và trả JSON đúng schema:
- supplier_name: tên nhà cung cấp (null nếu không thấy).
- note: ghi chú ngắn hoặc số hóa đơn nếu thấy (null nếu không).
- shipping_fee: phí giao hàng theo VND (số nguyên >= 0, mặc định 0).
- lines: các dòng hàng hóa trên hóa đơn:
  - raw_name: tên hàng ghi trên hóa đơn.
  - ingredient_id: chọn đúng id trong danh sách nguyên liệu dưới đây nếu khớp rõ ràng; nếu không chắc thì để null.
  - qty: số lượng nhập (số nguyên dương; quy đổi theo đơn vị nguyên liệu khớp nếu cần).
  - unit_price: đơn giá 1 đơn vị theo VND (số nguyên >= 0, hoặc null nếu hóa đơn không ghi giá).
  - unit: đơn vị ghi trên hóa đơn.

${hints}`;

  let res: Response;
  try {
    res = await fetchFn(`${BASE}/${encodeURIComponent(model)}:generateContent`, {
      method: "POST",
      headers: { "content-type": "application/json", "x-goog-api-key": apiKey },
      body: JSON.stringify({
        contents: [{
          role: "user",
          parts: [
            { text: prompt },
            { inlineData: { mimeType: req.mimeType, data: req.imageBase64 } },
          ],
        }],
        generationConfig: {
          temperature: 0,
          responseMimeType: "application/json",
          responseJsonSchema: OCR_SCHEMA,
        },
      }),
      signal: AbortSignal.timeout(30_000),
    });
  } catch {
    throw new LlmBusyError();
  }
  if (res.status === 429 || res.status === 503) throw new LlmBusyError();
  if (!res.ok) throw new LlmUnavailableError(`AI_HTTP_${res.status}`);

  let parsed: unknown;
  try {
    const data = (await res.json()) as { candidates?: { content?: { parts?: { text?: string }[] } }[] };
    const text = (data.candidates?.[0]?.content?.parts ?? [])
      .map((p) => p.text ?? "")
      .join("")
      .trim();
    parsed = JSON.parse(text);
  } catch {
    throw new LlmUnavailableError("AI_BAD_RESPONSE");
  }
  return normalizeOcrResult(parsed, new Set(req.ingredients.map((i) => i.id)));
}

function normalizeOcrResult(raw: unknown, validIds: Set<string>): OcrResult {
  const obj = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const linesRaw = Array.isArray(obj.lines) ? obj.lines : [];
  const lines: OcrLine[] = [];
  for (const row of linesRaw.slice(0, 50)) {
    if (!row || typeof row !== "object") continue;
    const r = row as Record<string, unknown>;
    const rawName = typeof r.raw_name === "string" ? r.raw_name.trim() : "";
    const qty = Math.round(Number(r.qty ?? 0));
    if (!rawName || !Number.isFinite(qty) || qty <= 0) continue;
    const ingId = typeof r.ingredient_id === "string" && validIds.has(r.ingredient_id)
      ? r.ingredient_id
      : null;
    const priceNum = r.unit_price == null ? null : Math.round(Number(r.unit_price));
    lines.push({
      raw_name: rawName,
      ingredient_id: ingId,
      qty,
      unit_price: priceNum != null && Number.isFinite(priceNum) && priceNum >= 0 ? priceNum : null,
      unit: typeof r.unit === "string" && r.unit.trim() ? r.unit.trim() : null,
    });
  }
  const ship = Math.round(Number(obj.shipping_fee ?? 0));
  return {
    supplier_name: typeof obj.supplier_name === "string" && obj.supplier_name.trim()
      ? obj.supplier_name.trim()
      : null,
    note: typeof obj.note === "string" && obj.note.trim() ? obj.note.trim() : null,
    shipping_fee: Number.isFinite(ship) && ship >= 0 ? ship : 0,
    lines,
  };
}
