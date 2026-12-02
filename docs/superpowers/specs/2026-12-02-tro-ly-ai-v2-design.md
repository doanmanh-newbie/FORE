# Trợ lý AI v2: hướng dẫn, rà soát, khóa VIP — Thiết kế ngắn

Ngày: 2026-12-02 · Trạng thái: chờ duyệt · Bổ sung cho `2026-12-02-tro-ly-ai-design.md`

## 1. Mục đích

- Chủ quán muốn câu trả lời đầy đủ hơn, hỏi được cách dùng từng chức năng (làm thế nào, tác dụng, giúp gì được).
- Muốn AI tự rà soát thay chủ để tiết kiệm thời gian, và trả lời được câu chung/nhận xét về app.
- Trợ lý tốn tiền Gemini và chịu giới hạn tốc độ, nên chỉ mở cho tài khoản đã "nạp VIP 50.000đ" (demo lớp: ai nạp thì được dùng).

## 2. Mục tiêu / Không làm

**Mục tiêu**
1. Trả lời dài vừa đủ: tóm tắt một câu, rồi 3–6 gạch đầu dòng khi cần; vẫn có khối Nguồn.
2. Hỏi cách dùng app: AI dựa trên một bản hướng dẫn từng màn (tên màn, dùng để làm gì, các bước, lợi ích).
3. Nút **"Rà soát hôm nay"** (cách A): một lần bấm, AI tự tra ca đỏ/chưa xử lý, nguyên liệu sắp hết, hao hụt bất thường, thiếu giá vốn, nhân viên mới, rồi trả danh sách việc cần làm, việc gấp xếp trên.
4. Câu gợi ý mới: "Hôm nay tôi cần kiểm tra gì?", "Tóm tắt quán hôm nay", "Fore giúp mình được gì?".
5. Khóa VIP: chỉ tài khoản trong danh sách được hỏi; người khác thấy thông báo "Hỏi Fore là tính năng VIP, nạp 50.000đ để sử dụng".
6. Sửa bộ chặn số quá chặt với số đếm (câu "tổng bao nhiêu nhân viên" đang bị "Mình chưa chắc con số này").

**Không làm**
- Không thao tác thay chủ (vẫn chỉ đọc). Không thanh toán trong app: nạp VIP làm ngoài app, người quản trị thêm email vào danh sách.
- Không giao diện quản lý danh sách VIP (thêm bằng SQL trên Supabase).

**Thất bại dù chạy được nếu**
- Người không trong danh sách vẫn hỏi được (chặn ở app mà server không chặn).
- Nhận xét về app thành lời quảng cáo hoặc bịa chức năng không có trong bản hướng dẫn.
- Số liệu trong câu trả lời không nằm trong dữ liệu đã tra (bộ chống bịa số vẫn giữ).

## 3. Các cách xây khóa VIP

| Cách | Đánh đổi | Kết quả |
|---|---|---|
| **A. Bảng `assistant_vip` (email) trong database, kiểm ở server** | Thêm người = một dòng SQL, không phải deploy; server là nơi chặn thật | **Chọn** |
| B. Ghi cứng email trong code Edge Function | Nhanh nhưng mỗi người nạp thêm phải deploy lại; email nằm trong repo | Loại |
| C. Chỉ ẩn nút trong app | Ai gọi thẳng API vẫn dùng được | Loại |

## 4. Thiết kế

**Khóa VIP**
- Bảng `assistant_vip(email text primary key, note text, created_at)`, email viết thường. RLS bật, không cấp quyền cho app; chỉ hàm `security definer` đọc. Dòng đầu (email chủ dự án) thêm bằng SQL thủ công, không ghi vào file trong repo.
- Hàm mới `assistant_access()` → `{allowed: bool}`: email trong JWT (`auth.jwt()->>'email'`, viết thường) có trong bảng, và người gọi là chủ quán.
- `assistant_take_quota()` kiểm tra điều kiện đó trước tiên; không đạt thì `raise exception 'VIP_REQUIRED'`. Edge Function đổi mã này thành HTTP 403 `VIP_REQUIRED`.
- App: mở màn Hỏi Fore thì gọi `assistant_access()`; không được phép → hiện thẻ khóa (biểu tượng khóa, "Hỏi Fore là tính năng VIP", "Nạp VIP 50.000đ để sử dụng", liên hệ nhóm), không có ô nhập. Nếu server vẫn trả `VIP_REQUIRED` thì hiện cùng thẻ.
- Tài khoản đăng nhập bằng số điện thoại (không có email) coi như chưa VIP.

**Trợ lý**
- `prompt.ts`: bỏ giới hạn "câu ngắn", cho phép trả lời có cấu trúc; thêm phạm vi "hướng dẫn dùng app và nhận xét app dựa trên bản hướng dẫn"; vẫn từ chối kiến thức ngoài (thị trường, code, bài tập).
- Bản hướng dẫn app: file `supabase/functions/owner-assistant/app_guide.ts` (mình soạn từ các màn thật trong `lib/features`, bạn đọc lại để sửa), nhúng vào system prompt.
- Công cụ mới `ra_soat_hom_nay`: chạy các RPC có sẵn (dashboard, danh sách ca cần xử lý, nguyên liệu, hao hụt, đội ngũ) trong một lần gọi, trả gói gọn → giảm số lần gọi Gemini (tốt cho tốc độ và hạn mức).
- Bộ chặn số: chấp nhận số đếm hợp lý (số phần tử mảng, số phần tử theo điều kiện `active`), không chấp nhận số tự tính tiền.
- `facts` tối đa 5; nút "Rà soát hôm nay" gửi một câu cố định tới trợ lý.

**Kiểm thử**: test cho gate (`VIP_REQUIRED` → 403), test Flutter cho thẻ khóa và nút rà soát, ca SQL trong `98_assistant.sql` cho email có/không có trong danh sách.

## 5. Để người xây quyết

Cách trình bày thẻ khóa và nút "Rà soát hôm nay"; số gạch đầu dòng tối đa; chi tiết các RPC mà `ra_soat_hom_nay` gọi.
