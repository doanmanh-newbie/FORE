// Bộ kiểm số: mọi con số trong câu trả lời phải có trong kết quả công cụ của lượt đó
// (hoặc trong câu hỏi). Phép tính chỉ do SQL làm, nên số "tự tính" sẽ bị chặn.

const NUMBER_RE = /\d+(?:[.,]\d+)*(?:\s*(k|tr|triệu|nghìn|ngàn)(?!\p{L}))?/giu;

const MULTIPLIER: Record<string, number> = {
  k: 1_000,
  "nghìn": 1_000,
  "ngàn": 1_000,
  tr: 1_000_000,
  "triệu": 1_000_000,
};

function parseVietnamese(raw: string): number {
  // "1.200.000,5": "." giữa nhóm 3 chữ số là hàng nghìn, "," là thập phân.
  const [intPart, ...rest] = raw.split(",");
  let value: number;
  const groups = intPart.split(".");
  if (groups.length > 1 && groups.slice(1).every((g) => g.length === 3)) {
    value = Number(groups.join(""));
  } else {
    value = Number(intPart); // "12.5" kiểu Anh
  }
  if (rest.length > 0) value = Number(`${Math.trunc(value)}.${rest.join("")}`);
  return value;
}

function normalize(n: number): number {
  return Math.round(n * 10_000) / 10_000;
}

/** Các số trong một đoạn chữ, đọc theo kiểu Việt (412.000đ, 12,5%, 38k, 1,2 triệu). */
export function extractNumbers(text: string): number[] {
  const out: number[] = [];
  for (const m of text.matchAll(NUMBER_RE)) {
    const numeric = m[0].replace(/\s*(k|tr|triệu|nghìn|ngàn)$/iu, "");
    let value = parseVietnamese(numeric);
    if (m[1]) value *= MULTIPLIER[m[1].toLowerCase()] ?? 1;
    if (Number.isFinite(value)) out.push(normalize(value));
  }
  return out;
}

/** Tập số được phép: lá số, số trong chuỗi (gồm năm/tháng/ngày của ngày ISO), độ dài mảng, số trong câu hỏi. */
export function allowedNumbers(toolResults: unknown[], question: string): Set<number> {
  const allowed = new Set<number>([0, 1]);
  const visit = (value: unknown): void => {
    if (typeof value === "number") {
      if (Number.isFinite(value)) allowed.add(normalize(value));
    } else if (typeof value === "string") {
      for (const n of extractNumbers(value)) allowed.add(n);
      if (/^-?\d+(\.\d+)?$/.test(value.trim())) allowed.add(normalize(Number(value)));
    } else if (Array.isArray(value)) {
      allowed.add(value.length);
      value.forEach(visit);
    } else if (value && typeof value === "object") {
      Object.values(value).forEach(visit);
    }
  };
  toolResults.forEach(visit);
  for (const n of extractNumbers(question)) allowed.add(n);
  // Số âm trong dữ liệu (lệch -200) thường được viết không dấu trong câu.
  for (const n of [...allowed]) if (n < 0) allowed.add(-n);
  return allowed;
}

export function checkAnswer(answer: string, allowed: Set<number>): { ok: boolean; unknown: number[] } {
  const unknown = extractNumbers(answer).filter((n) => n !== 0 && n !== 1 && !allowed.has(n));
  return { ok: unknown.length === 0, unknown };
}
