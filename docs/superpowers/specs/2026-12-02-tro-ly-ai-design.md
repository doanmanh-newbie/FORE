# Trợ lý AI cho chủ quán — Thiết kế

Ngày: 2026-12-02 · Trạng thái: đã duyệt · Kế hoạch: `docs/superpowers/plans/2026-12-02-tro-ly-ai.md` · Bản bổ sung v2: `docs/superpowers/specs/2026-12-02-tro-ly-ai-v2-design.md`

## 1. Mục đích

Chủ quán hỏi bằng câu thường ("hôm nay có nhân viên mới không?", "hôm nay lãi bao nhiêu?",
"hôm nay hao hụt bao nhiêu?") và nhận ngay câu trả lời, thay vì lướt qua nhiều tab.
Mỗi câu trả lời **ghi rõ đọc dữ liệu ở màn nào** và có nút mở đúng màn đó để tự kiểm.

Lý do: chủ quán thường không đứng quán; mục tiêu của Fore là chủ tin được con số mà không phải
có mặt. Trợ lý rút ngắn đường từ câu hỏi tới con số, không thay thế các màn hiện có.

## 2. Mục tiêu / Không làm / Thất bại nếu

**Mục tiêu**
- Hỏi được mọi thứ có trong app: ca và đối soát, doanh thu, lợi nhuận, hao hụt, kho và nguyên liệu,
  giá nhập, thực đơn và giá bán, nhân sự, nhật ký.
- Câu trả lời ngắn, tiếng Việt, có khối **Nguồn** (tên màn + nút "Mở").
- Từ chối lịch sự mọi thứ ngoài app: so sánh thị trường, viết code, giải bài tập, kiến thức chung…

**Không làm (bản này)**
- Không thao tác thay chủ: không tạo phiếu, không đổi giá, không duyệt kiểm kê. Chỉ đọc.
- Không cho nhân viên dùng (xem §4).
- Không lưu lịch sử hội thoại lên server; đóng màn là mất.
- Không giọng nói.

**Thất bại dù chạy được nếu**
- Trợ lý đưa ra một con số không có trong dữ liệu đã lấy, hoặc tự tính sai.
- Trợ lý trả lời được dữ liệu của quán khác, hoặc lộ số tồn/giá cho người không có quyền.
- Trợ lý "đoán" khi thiếu dữ liệu (ví dụ thiếu giá vốn mà vẫn nói lãi X đồng).

## 3. Cách xây đã chọn: AI tự chọn công cụ tra dữ liệu (cách A)

| Cách | Đánh đổi | Kết quả |
|---|---|---|
| **A. AI gọi danh sách công cụ chỉ đọc** | Hỏi được mọi mục, mọi ngày; tốn công nhất, mỗi câu chậm hơn một chút | **Đã chọn** |
| B. Gom sẵn gói tóm tắt hôm nay | Nhanh làm, nhưng chỉ biết nội dung trong gói | Loại: không đáp ứng "cái gì trong app cũng hỏi được" |
| C. Bắt từ khóa + mẫu câu | An toàn, miễn phí; hỏi lệch chữ là hỏng, không phải AI | Loại |
| (AI tự viết SQL) | — | Loại: phá nguyên tắc quyền nằm ở database |

## 4. Thiết kế

### 4.1. Luồng

```text
Màn "Hỏi Fore" (Flutter, chỉ chủ quán)
  → AssistantRepository (data) → supabase.functions.invoke('owner-assistant', {messages})
     (gửi kèm JWT của chủ quán như mọi lời gọi khác)
  → Edge Function owner-assistant (TypeScript/Deno)
       1. Tạo Supabase client bằng JWT của người gọi (KHÔNG dùng service_role)
       2. Gọi my_session_context / my_permissions → không phải chủ quán thì trả 403
       3. Vòng lặp Claude + công cụ: AI chọn công cụ → function gọi RPC có sẵn bằng JWT người gọi
       4. Trả {answer, sources[], facts[]} cho app
  → App hiển thị câu trả lời + thẻ số liệu + khối Nguồn có nút "Mở"
```

Điểm mấu chốt: công cụ gọi **đúng các RPC app đang dùng, bằng chính phiên đăng nhập của chủ**.
Vì vậy RLS, `app_shop_id()` và phân quyền hiện có tự áp dụng; AI không bao giờ chọn được `shop_id`.

### 4.2. Danh sách công cụ (chỉ đọc)

Mỗi công cụ = một hàm TS trong Edge Function, gọi RPC sẵn có, trả JSON gọn kèm `source`
(mã màn). Tham số ngày do AI chọn trong giới hạn (tối đa 62 ngày, như `owner_dashboard`).

| Công cụ | RPC dùng | Màn nguồn |
|---|---|---|
| `tong_quan(tu, den)` | `owner_dashboard` | Tổng quan |
| `doanh_thu_theo_ngay(tu, so_ngay)` | `owner_sales_trend` | Tổng quan (biểu đồ) |
| `loi_nhuan(tu, den)` | **RPC mới** `owner_profit_summary` (§4.4) | Tổng quan (dòng lợi nhuận mới) |
| `danh_sach_ca(tu, den, loc)` | `owner_shift_list` | Đối soát |
| `chi_tiet_doi_soat(ca)` | `reconcile_shift`, `reconcile_cash` | Chi tiết đối soát ca |
| `hao_hut(tu, den)` | `inv_waste_overview` | Kho → Hao hụt |
| `kho_va_nguyen_lieu()` | `inv_catalog` / `ingredient_list` | Kho → Nguyên liệu |
| `tuan_yen_tam(tu, den)` | `inv_week_review` | Kho → Một tuần yên tâm |
| `thuc_don()` | `menu_overview` | Thực đơn |
| `doi_ngu()` | `team_overview` (có `joined_at`) | Thêm → Nhân viên |
| `nhat_ky(tu, den)` | `audit_feed` | Cài đặt → Nhật ký |

Tên hàm RPC và tham số phải được đối chiếu lại khi viết code (danh sách trên lấy từ `database/0*.sql`).

### 4.3. Chống bịa số và chống lạc đề

- **Prompt hệ thống**: chỉ trả lời về quán hiện tại dựa trên kết quả công cụ; ngoài phạm vi thì
  trả câu từ chối cố định; thiếu dữ liệu thì nói "chưa có dữ liệu", không ước đoán.
- **Kết quả có cấu trúc**: AI trả `{answer, sources: [mã màn], facts: [{label, value, tool_call_id}]}`
  qua structured output. `facts` phải trỏ về một lần gọi công cụ.
- **Kiểm số ở server**: mọi con số xuất hiện trong `answer` phải có trong kết quả công cụ của lượt đó
  (so sau khi chuẩn hóa định dạng VND/đơn vị). Không khớp → thay bằng câu "Mình chưa chắc con số này,
  bạn mở màn nguồn để xem" kèm nguồn. Phép tính chỉ do SQL làm.
- **Dữ liệu do người nhập** (tên nguyên liệu, lý do hao hụt, ghi chú) được bọc rõ là dữ liệu,
  không phải lệnh, trong kết quả công cụ.
- Prompt chỉ là lớp lịch sự; lớp an toàn thật là: chỉ chủ quán, công cụ chỉ đọc, JWT của người gọi.

### 4.3b. Câu hỏi "tại sao"

Ví dụ: "Tại sao hôm nay lãi thấp?", "Vì sao ca chiều bị đỏ?", "Sao sữa hụt nhiều thế?".
Trợ lý **giải thích bằng những gì dữ liệu cho thấy**, không đoán nguyên nhân ngoài dữ liệu:
- Tra các công cụ liên quan rồi nêu **các yếu tố có trong dữ liệu**: nguyên liệu lệch nhiều nhất và
  lượng lệch (từ đối soát), các lần ghi hao hụt và lý do, giá nhập vừa tăng, món thiếu giá vốn,
  số bill so với hôm qua, món bán nhiều/ít.
- **So sánh bằng cách nêu cả hai con số** ("hôm nay 1.250.000đ, hôm qua 1.800.000đ"), không tự
  tính hiệu hay phần trăm (bộ kiểm số sẽ chặn số tự tính). Phần trăm/hiệu chỉ dùng khi RPC trả sẵn.
- Kết thúc bằng câu cố định khi nguyên nhân thật nằm ngoài dữ liệu:
  `"Dữ liệu chỉ cho thấy các yếu tố trên; nguyên nhân cụ thể bạn nên hỏi lại ca trực."`
- **Không quy lỗi cho người**: không nói ai gian lận/lấy cắp, không suy đoán động cơ. Được nêu sự kiện
  có tên trong dữ liệu (ví dụ "ca do An mở, lệch sữa 800 ml"), không kết luận.
- Hỏi "tại sao" về thứ ngoài app (vì sao thị trường giảm, vì sao khách ít đi nói chung) → từ chối như §2.
- Trả lời dạng: một câu tóm tắt → 2–4 gạch đầu dòng yếu tố, mỗi dòng kèm nguồn → câu cố định trên.

### 4.4. RPC mới: `owner_profit_summary(p_from, p_to)`

Hiện chưa có chỗ nào tính lợi nhuận theo ngày (chỉ có biên lợi nhuận từng món ở Thực đơn).
Thêm vào `database/03_read_apis.sql`, `security definer`, chỉ chủ quán:
- doanh thu (đã trừ giảm giá) theo khoảng ngày kinh doanh (bắt đầu 06:00);
- giá vốn = Σ số bán × định lượng công thức × `ingredients.unit_cost`;
- lợi nhuận gộp = doanh thu − giá vốn; kèm danh sách món **thiếu giá vốn**.
  Thiếu giá ở bất kỳ món đã bán nào → trả `profit = null`, `status = 'unknown'` và lý do,
  đúng nguyên tắc "chưa biết không phải ổn".
- Hiển thị thêm một dòng "Lợi nhuận gộp hôm nay" ở Tổng quan để câu trả lời có màn nguồn thật.
- Test SQL trong `database/tests/` (PGlite runner `tool/sql_tests/run.mjs`).

### 4.5. Dẫn tới màn ("Mở")

App phần lớn mở màn bằng `Navigator.push`, chỉ có 13 route đặt tên. Thêm một bảng
`AssistantDestination` (enum mã màn → hàm mở) trong `features/assistant/presentation/`,
dùng lại cách `owner_home_screen` đang chuyển tab (`_openTab`) và push màn chi tiết
(ví dụ chi tiết đối soát cần `shift_id` — lấy từ `sources[].params`).
Mã màn lạ → nút không hiện, câu trả lời vẫn hiện.

### 4.6. Giao diện (người dùng chọn mẫu A)

**Nút nổi "Hỏi Fore" ở mọi màn của chủ quán** (góc dưới phải, phía trên thanh điều hướng) →
màn hội thoại toàn màn hình. Gắn một lần trong `MaterialApp.builder` (dùng `appNavigatorKey` để
push), không sửa từng màn. Chỉ hiện khi phiên là `SessionReady` với vai trò chủ; **ẩn** khi:
đang ở màn Hỏi Fore, đang ở chế độ bán hàng của chủ (`OpsHomeScreen`), bàn phím đang mở, hoặc
chưa đăng nhập/đang ở luồng nhân viên. Server vẫn chặn người không phải chủ (§4.1), nút chỉ là lối vào.

Nút "Mở" cần đổi tab ở trang chủ của chủ từ bất kỳ đâu: thêm `OwnerTabRequests`
(ChangeNotifier, cấp ở `app.dart`) — trợ lý gọi `request(tab)`, `owner_home_screen` lắng nghe,
pop về trang chủ rồi đổi tab.

```text
┌ Hỏi Fore ──────────────────────── ✕ ┐
│  [Hôm nay lãi bao nhiêu?]  [Hao hụt?]│  ← 3–4 câu gợi ý
│                                      │
│  Bạn: hôm nay hao hụt bao nhiêu?     │
│  Fore: Hôm nay ghi 3 lần hao hụt,    │
│  tổng 412.000đ; nhiều nhất là sữa    │
│  tươi (1,2 lít, đổ vỡ).              │
│   ┌ 412.000đ  hao hụt hôm nay ┐      │  ← facts
│   Nguồn: Kho → Hao hụt  [Mở]         │  ← sources
│ ─────────────────────────────────────│
│  [ Hỏi về quán của bạn…        ] [➤] │
└──────────────────────────────────────┘
```

Dùng design system `core/design`; tôn trọng giảm chuyển động; trạng thái đang trả lời / lỗi mạng /
hết lượt hỏi có câu tiếng Việt.

### 4.7. Model và chi phí

- **Lớp AI tách riêng, đổi được nhà cung cấp**: `supabase/functions/owner-assistant/llm/` có một
  interface chung (gửi tin + danh sách công cụ → nhận lời gọi công cụ hoặc câu trả lời có cấu trúc)
  và hai bản cài: `gemini.ts`, `claude.ts`. Chọn bằng secret `AI_PROVIDER` (`gemini` | `claude`) và
  `AI_MODEL`. Vòng lặp công cụ, kiểm số, kiểm quyền, nguồn dùng chung, không phụ thuộc nhà cung cấp.
- **Giai đoạn demo/báo cáo (người dùng đã chọn): Google Gemini, dòng Flash, gói miễn phí.**
  Dùng function calling của Gemini; tên model cụ thể lấy bản Flash mới nhất còn gói free tại lúc
  triển khai, đặt trong `AI_MODEL`. Gói free có thể dùng dữ liệu gửi lên để cải thiện sản phẩm và
  giới hạn lượt gọi/phút → **chỉ dùng với quán [DEMO]**; khi bị giới hạn lượt, trả câu
  "Trợ lý đang bận, thử lại sau ít phút".
- **Khi có quán thật**: đổi sang Claude Haiku 5.5 (`claude-haiku-5-5`) qua SDK `@anthropic-ai/sdk`,
  Messages API + tool use, effort `low`, cache prompt hệ thống + danh sách công cụ. Chỉ đổi secret.
  `claude.ts` viết sẵn nhưng chưa bắt buộc chạy thử ở giai đoạn này.
- Khóa (`GEMINI_API_KEY`, sau này `ANTHROPIC_API_KEY`) đặt bằng `supabase secrets set`,
  không bao giờ nằm trong Flutter hay Git.
- Tiết kiệm token: chỉ gửi các trường cần thiết từ kết quả RPC, không gửi nguyên JSON màn hình.
- Giới hạn: tối đa N câu/quán/ngày (mặc định 50, cấu hình trong `app_config`), tối đa 6 lượt gọi
  công cụ mỗi câu, lịch sử gửi lên tối đa 10 tin gần nhất.
- Ghi `log_event` mỗi câu hỏi (không ghi nội dung câu trả lời) để admin xem số lượng.

### 4.8. Kiểm thử

Theo quy ước "test vừa đủ":
- Deno test cho bộ kiểm số (§4.3) và kiểm quyền chủ quán (giả lập RPC).
- Test SQL cho `owner_profit_summary` (đủ giá / thiếu giá).
- Widget test màn "Hỏi Fore": hiện câu trả lời, nguồn, nút Mở; trạng thái lỗi.
- Thử tay với quán [DEMO]: 3 câu ví dụ + 1 câu ngoài lề + 1 câu cố tình hỏi số không có.

## 5. Quyết định đã có / phần để người xây tự quyết

**Người dùng đã quyết**: cách A; chỉ đọc, trả lời kèm màn nguồn; mọi thứ trong app hỏi được;
ngoài app thì từ chối; demo dùng Gemini Flash gói miễn phí; giao diện mẫu A (màn chat riêng);
nút Hỏi Fore ở mọi màn; chỉ chủ quán được hỏi.

**Quyết định của Claude (có thể sửa)**: không lưu lịch sử; cách trả lời câu "tại sao" (§4.3b); ẩn nút ở chế độ bán hàng;
lớp AI đổi được nhà cung cấp, Claude Haiku 5.5 khi chạy thật; giới hạn ở §4.7;
thêm RPC lợi nhuận và dòng lợi nhuận ở Tổng quan.

**Để người xây tự quyết**: câu chữ prompt, định dạng JSON công cụ, cách chuẩn hóa số khi kiểm,
câu gợi ý, chi tiết giao diện trong khuôn design system.
