// Ngày kinh doanh của quán bắt đầu 06:00 giờ Việt Nam (UTC+7, không có giờ mùa hè).
const HOUR = 60 * 60 * 1000;
export const DAY_MS = 24 * HOUR;
const VN_OFFSET = 7 * HOUR;
const OPEN_HOUR = 6 * HOUR;

/** 06:00 giờ VN của ngày kinh doanh chứa `now` (trước 06:00 là 06:00 hôm trước). */
export function businessDayStart(now: Date): Date {
  const shifted = now.getTime() + VN_OFFSET - OPEN_HOUR;
  const dayStart = Math.floor(shifted / DAY_MS) * DAY_MS;
  return new Date(dayStart + OPEN_HOUR - VN_OFFSET);
}

/** Ngày kinh doanh dạng YYYY-MM-DD (theo lịch VN) của `now`. */
export function businessDate(now: Date): string {
  return new Date(businessDayStart(now).getTime() + VN_OFFSET).toISOString().slice(0, 10);
}

/** Mốc 06:00 giờ VN của ngày kinh doanh `YYYY-MM-DD`; chuỗi sai trả null. */
export function businessDateStart(date: string): Date | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date);
  if (!m) return null;
  const ms = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  const d = new Date(ms);
  if (d.toISOString().slice(0, 10) !== date) return null;
  return new Date(ms + OPEN_HOUR - VN_OFFSET);
}
