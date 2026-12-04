# Kiến trúc hệ thống Fore

Tài liệu bàn giao cho người bảo trì sau. Đọc xong phải trả lời được: **muốn sửa X thì mở file nào**, và **sửa xong kiểm tra bằng gì**.

> Tài liệu này thay cho `kien-truc-flutter.md` và `kien-truc-code.md` (hai file cũ nay chỉ trỏ về đây).
> Khi đổi cấu trúc thư mục, thêm tính năng hay thêm file SQL, **cập nhật tài liệu này trong cùng PR**.

---

## 1. Bức tranh tổng thể

```text
┌───────────────────────────┐      ┌────────────────────────────────────────┐
│  App Flutter (lib/)       │      │  Supabase                              │
│  - main.dart     (quán)   │ RPC  │  - Postgres: bảng + hàm SQL (database/)│
│  - main_admin.dart (admin)│ ───► │  - Auth: đăng nhập email/SĐT/OTP       │
│                           │ ◄─── │  - Realtime: báo thay đổi cho app      │
└───────────────────────────┘ live │  - Storage: ảnh món                    │
             │                     │  - Edge function: send-owner-push      │
             ▼                     └────────────────────────────────────────┘
┌───────────────────────────┐
│  Firebase                 │  Analytics, Crashlytics, push (FCM),
│                           │  Hosting cho trang web (web/)
└───────────────────────────┘
```

Nguyên tắc lớn nhất: **nghiệp vụ và quyền nằm ở database**. App chỉ gọi hàm SQL (RPC) và hiển thị. Công thức đối soát, kiểm tra quyền chủ quán/nhân viên, ràng buộc tiền và kho đều viết bằng SQL trong `database/`. Ẩn nút trên giao diện **không** phải là phân quyền.

---

## 2. Cấu trúc thư mục gốc

| Thư mục / file | Chứa gì |
|---|---|
| `lib/` | Toàn bộ code Dart của app (xem mục 3) |
| `database/` | Schema Supabase: 9 file SQL đánh số là nguồn duy nhất (xem mục 5) |
| `supabase/functions/` | Edge function (hiện có `send-owner-push`) |
| `test/` | Test Flutter (widget, controller, hợp đồng với database) |
| `web/` | File web tĩnh: `index.html`, trang tải app `tai-app/`, chính sách `chinh-sach/` |
| `assets/` | Ảnh, icon, font |
| `android/` | Cấu hình build Android (icon app, Firebase) |
| `tool/` | Script hỗ trợ (xem mục 7) |
| `docs/` | Tài liệu dự án |
| `env.json` | `SUPABASE_URL`, `SUPABASE_ANON_KEY` cho máy dev. **Không commit khóa thật** |
| `DESIGN.md`, `PRODUCT.md` | Quy tắc thiết kế giao diện và mô tả sản phẩm |
| `CONTRIBUTING.md` | Quy tắc nhánh, commit, PR và quy tắc nghiệp vụ bắt buộc |

---

## 3. Cấu trúc `lib/`

```text
lib/
  main.dart             Điểm vào app quán: đọc env, khởi tạo Supabase, Firebase, tạo repository
  main_admin.dart       Điểm vào app quản trị (build riêng, xem docs/admin-web.md)
  app/
    app.dart            Composition root: đăng ký mọi repository/controller bằng Provider
    app_routes.dart     Tên route + bảng điều hướng + "đăng nhập xong đi đâu"
  core/                 Thành phần dùng chung, không thuộc tính năng nào
  features/<tên>/       Mỗi tính năng một thư mục, chia 4 lớp
  admin/                App quản trị (cũng chia domain/data/presentation)
```

### 3.1. Bốn lớp trong một tính năng

```text
features/<tên>/
  presentation/   Màn hình, widget. Chỉ vẽ và chuyển sự kiện cho controller.
  application/    Controller (ChangeNotifier). Giữ trạng thái, kiểm tra ô nhập, gọi repository.
  domain/         Model dữ liệu + interface repository (hợp đồng). Không phụ thuộc Flutter/Supabase.
  data/           Cài đặt interface: gọi RPC Supabase, đổi JSON thành model, đổi lỗi thành AppFailure.
```

Luồng một thao tác:

```text
Widget (presentation)
  → Controller (application)
    → XxxRepository  (interface, domain)
      → RpcXxxRepository (data) → RpcClient.call('ten_ham_sql', {...})
        → Hàm SQL trong database/0x_*.sql
```

**Quy tắc phụ thuộc (bắt buộc):**

- Màn hình không import `supabase_flutter`, không viết tên bảng hay tên hàm SQL.
- Controller không import `package:flutter/material.dart`.
- `domain/` không import Flutter, Supabase hay widget.
- Chỉ `data/` gọi Supabase. Ngoại lệ hiện có, đã chấp nhận: `main.dart`, `main_admin.dart`, `app/app.dart`, `admin/admin_app.dart` (khởi tạo), `core/realtime/live_feed.dart` (realtime), `owner/menu/menu_image_service.dart` (Storage ảnh), `owner/presentation/owner_home_screen.dart`. Đừng thêm ngoại lệ mới.
- Không bao giờ đặt khóa `service_role` trong Flutter.

### 3.2. Bản đồ tính năng: sửa gì, vào đâu

| Muốn sửa | Thư mục |
|---|---|
| Đăng nhập, đăng ký, quên mật khẩu, splash, onboarding, nhân viên đăng nhập | `features/auth/` |
| Trang chủ theo vai trò (chủ quán / nhân viên) | `features/home/` |
| Bán hàng: sơ đồ bàn, hóa đơn, mang đi, thanh toán, hóa đơn đã trả | `features/sales/` |
| Kho: nhập hàng, nguyên liệu, nhà cung cấp, hao hụt, quỹ tiền, tổng kết tuần | `features/inventory/` |
| Kiểm kho | `features/stocktake/` (và `inventory/presentation/stocktake_screens.dart`) |
| Dashboard chủ quán, thông báo | `features/owner/presentation/`, `owner/application`, `owner/data` |
| Thực đơn: món, danh mục, giá, công thức, topping, ảnh | `features/owner/menu/` |
| Đối soát cuối ca/ngày | `features/owner/reconcile/` |
| Mở ca | `features/shift/` |
| Đóng ca, trạng thái "chưa có ca" | `features/shift/operations/` |
| Tạo quán, mời và tham gia quán, hộp thư lời mời, đội ngũ | `features/shop/` |
| Cài đặt: hồ sơ quán, sơ đồ bàn, vai trò, phân quyền, nhật ký, hỗ trợ | `features/settings/` |
| Tab "Thêm" | `features/more/` |
| App quản trị (quán, người dùng, lỗi, sự kiện, cấu hình) | `lib/admin/` |

Một số thư mục (`owner/menu`, `owner/reconcile`) để model, repository và view chung một chỗ thay vì tách 4 lớp. Khi sửa ở đó cứ theo tên file: `*_models.dart`, `*_repository.dart`, `*_store.dart` / `*_controller.dart`, `*_view.dart`.

### 3.3. `core/`: phần dùng chung

| Thư mục | Dùng khi |
|---|---|
| `core/design/` | Design system: màu (`colors.dart`), chữ (`typography.dart`), khoảng cách (`spacing.dart`), nút, header, sheet, empty/error state. Có trang xem thử ở route `/__design` (`gallery_screen.dart`) |
| `core/theme/` | ThemeData, chế độ sáng/tối (`theme_mode_toggle.dart`), màu và text style cũ |
| `core/widgets/` | Widget dùng lại: ô nhập, ô tiền, thẻ, nút loading, segmented, stepper, thanh điều hướng thích ứng… |
| `core/data/` | `RpcClient` (lớp gọi RPC duy nhất), `rpc_errors.dart` (đổi lỗi PostgREST thành `AppFailure`), `json_row.dart` |
| `core/errors/` | `AppFailure` (sealed class các loại lỗi), `failure_messages.dart` (câu báo lỗi tiếng Việt) |
| `core/application/` | Lớp nền cho controller: `ActionNotifier`, `LoadPhase` |
| `core/realtime/` | `LiveFeed` (nghe thay đổi realtime từ Supabase), `LiveSyncController` |
| `core/push/` | Đăng ký và nhận thông báo đẩy (FCM) |
| `core/remote_config/` | Cấu hình từ xa (bảng `app_config`), chặn bản app quá cũ |
| `core/telemetry/` | Ghi lỗi và sự kiện về database (`log_error`, `log_event`) |
| `core/permissions/` | Xin quyền thiết bị (thông báo, camera…) |
| `core/firebase/` | Khởi tạo Firebase (Analytics, Crashlytics) |
| `core/config/` | Đọc `env.json` (`AppConfig`), phiên bản app |
| `core/validation/` | `FieldValidator` và các lớp con kiểm tra ô nhập |
| `core/format.dart`, `phone.dart`, `vnd_words.dart`, `text.dart` | Định dạng tiền, số điện thoại, đọc số tiền thành chữ, xử lý chữ |

**Lưu ý trùng lặp:** `core/design/` (mới) và `core/theme/` + `core/widgets/` (cũ) cùng tồn tại, cả hai đều đang được dùng. Viết màn hình mới thì ưu tiên `core/design/`. Đổi màu thương hiệu thì phải kiểm tra **cả hai** chỗ. `empty_state.dart` có ở cả `core/design/` và `core/widgets/`.

---

## 4. Khởi động app và dependency injection

1. `main.dart` đọc `env.json` qua `--dart-define-from-file`. Thiếu cấu hình thì hiện màn hình lỗi khởi động.
2. Khởi tạo Supabase, theme, Firebase (lỗi Firebase không chặn app), cài bộ báo lỗi.
3. Tạo các repository thật (`SupabaseAuthRepository`, `SupabaseShiftRepository`, …) rồi đưa vào `ForeApp`.
4. `app/app.dart` dùng `MultiProvider` đăng ký repository và controller. **Thứ tự có ý nghĩa**: provider dạng proxy (đọc `SessionController`) phải nằm sau `SessionController`.
5. `SessionController` xác định trạng thái phiên (`SessionState` là sealed class), rồi `AppRoutes.routeFor` quyết định đi tới welcome, home, tạo quán, chờ lời mời hay bị thu hồi quyền.

Test thay repository thật bằng repository giả (fake), nên không cần mạng.

---

## 5. Database (`database/`)

### 5.1. Các module schema

Các file đánh số là **nguồn duy nhất** của schema. Sửa nghiệp vụ là sửa ở đây.

| File | Nội dung |
|---|---|
| `01_foundation.sql` | Nền: các bảng và ràng buộc. Nhiều quán, mọi dữ liệu nghiệp vụ có `shop_id` |
| `02_operations_reconciliation.sql` | Hàm vận hành ca, bán hàng và hàm đối soát (lõi của Fore) |
| `03_read_apis.sql` | Các hàm đọc cho màn hình (ca đang mở, báo cáo, danh sách…) |
| `04_membership_sessions.sql` | Thành viên, lời mời, mã tham gia quán, phiên và thiết bị nhân viên |
| `05_menu_management.sql` | Thực đơn, danh mục, giá, công thức |
| `06_menu_options.sql` | Tùy chọn món, topping |
| `07_inventory.sql` | Kho: nguyên liệu, nhà cung cấp, nhập hàng, kiểm kho, hao hụt, quỹ |
| `08_settings.sql` | Cài đặt quán, vai trò, phân quyền, nhật ký |
| `09_admin.sql` | Quản trị: `platform_admins`, `error_logs`, `events`, `app_config`, `login_ips` và RPC liên quan |
| `10_sales_insights.sql` | Chuyển bàn, gộp bill, tách món sang bill mới; báo cáo món, nhân viên, ca và chi nhánh |
| `11_loyalty.sql` | Khách hàng theo số điện thoại, lịch sử mua, điểm thưởng và voucher |

Thư mục phụ:

- `database/dev/`: script cho máy dev: reset schema, seed dữ liệu demo, `rebuild_test_database.sql` (file sinh tự động, **đừng sửa tay**). Các file reset **xóa dữ liệu**, không chạy trên database thật.
- `database/tests/`: bài kiểm tra SQL đánh số theo chủ đề (`91_inventory.sql`, `92_settings.sql`, …), `00_supabase_stub.sql` giả lập môi trường Supabase.
- `database/sim/`: dữ liệu mô phỏng để đánh giá đối soát.

Hướng dẫn cài database lên Supabase: [`HUONG_DAN_NHIEU_QUAN.md`](../HUONG_DAN_NHIEU_QUAN.md).

### 5.2. Quy ước giữa SQL và app

- App gọi hàm bằng `RpcClient.call('ten_ham', {'p_...': ...})`. Đổi tên hoặc tham số hàm SQL thì phải sửa repository trong `data/` tương ứng.
- Hàm SQL báo lỗi bằng `raise exception 'MA_LOI'` (chữ hoa tiếng Anh, ví dụ `NO_OPEN_SHIFT`). `core/data/rpc_errors.dart` biến mã đó thành `DatabaseFailure`, rồi `core/errors/failure_messages.dart` đổi thành câu tiếng Việt. **Thêm mã lỗi mới thì thêm câu báo lỗi** ở `failure_messages.dart`.
- RPC chưa có trên server (lỗi `PGRST202`) hiện thành lỗi `APP_API_MISSING`. Gặp lỗi này nghĩa là chưa chạy file SQL mới lên Supabase.
- Quy tắc nghiệp vụ bắt buộc (chi tiết trong `CONTRIBUTING.md`): tiền là số nguyên (đồng); hóa đơn, nhập, kiểm kê, hao hụt, nhật ký chỉ được thêm, không sửa, không xóa (hủy bằng cách đổi trạng thái kèm lý do); giá lưu theo thời điểm bán.

---

## 6. Các hướng dẫn thường gặp

### Sửa một chữ, màu hoặc bố cục trên màn hình
Tìm chính dòng chữ đó trong `lib/` để ra file `presentation/`. Màu và cỡ chữ lấy từ `core/design/` (`colors.dart`, `typography.dart`, `spacing.dart`). **Không** gõ thẳng `Color(0x...)`, `fontSize:` hay `fontFamily:`, vì `tool/check_design_tokens.dart` sẽ báo lỗi.

### Sửa logic một nút hoặc form
Màn hình gọi hàm nào của controller thì sửa hàm đó trong `application/`. Kiểm tra ô nhập dùng `core/validation/`.

### Thêm hoặc đổi dữ liệu lấy từ server
1. Sửa hoặc thêm hàm SQL trong file `database/0x_*.sql` đúng chủ đề, kèm bài test trong `database/tests/`.
2. Thêm field vào model trong `domain/`, thêm hàm vào interface repository.
3. Cài đặt trong `data/` (gọi RPC, đọc JSON).
4. Cập nhật repository giả trong `test/` cho khớp interface.
5. Chạy file SQL lên Supabase **trước** khi phát hành bản app gọi hàm mới.

### Thêm một tính năng mới
1. Tạo `features/<tên>/{domain,data,application,presentation}` (tạo từng thư mục một; lệnh `mkdir` kiểu `{a,b}` trên Windows có thể tạo ra thư mục tên lạ).
2. `domain/`: model và interface repository.
3. `data/`: `RpcXxxRepository` cài interface, đổi lỗi thành `AppFailure`.
4. `application/`: controller.
5. `presentation/`: màn hình.
6. Đăng ký repository/controller trong `app/app.dart`. Nếu là route riêng thì thêm vào `app/app_routes.dart`.
7. Viết test controller bằng repository giả.

### Thêm màn hình vào điều hướng
Thêm hằng route và nhánh `generate` trong `app/app_routes.dart`. Luôn dùng hằng trong `AppRoutes`, không gõ chuỗi route rời.

### Thông báo đẩy cho chủ quán
App đăng ký token ở `core/push/`. Gửi thông báo do edge function `supabase/functions/send-owner-push` làm. Test SQL liên quan: `database/tests/97_push.sql`.

---

## 7. Kiểm tra trước khi gộp PR

```bash
flutter analyze
flutter test
dart run tool/check_design_tokens.dart
```

| Công cụ | Dùng khi |
|---|---|
| `test/` | `test/features/` (controller, màn hình), `test/core/`, `test/admin/`. `database_contract_test.dart` và `database_error_codes_test.dart` kiểm tra app và SQL khớp tên hàm và mã lỗi |
| `database/tests/*.sql` | Chạy sau khi sửa SQL |
| `tool/build_install.sh` | Sinh lại `database/dev/rebuild_test_database.sql` từ 9 module. **Thêm module SQL mới thì thêm vào danh sách trong script này** |
| `tool/check_install_drift.sh` | So sánh schema dựng từ module với file rebuild (cần `psql`, `createdb`) |
| `tool/check_design_tokens.dart` | Bắt màu và cỡ chữ gõ cứng trong `lib/` |
| `tool/qr/` | Tạo mã QR cho trang tải app |

---

## 8. Build và phát hành

- **Chạy dev:** `flutter run --dart-define-from-file=env.json`
- **APK Android:** `flutter build apk --release --dart-define-from-file=env.json`
- **App quản trị (web):** xem [`admin-web.md`](admin-web.md)
- **Trang web / trang tải app:** Firebase Hosting, cấu hình trong `firebase.json`, nội dung tĩnh ở `web/`
- **Database:** chạy file SQL đã đổi lên Supabase (SQL Editor) theo [`HUONG_DAN_NHIEU_QUAN.md`](../HUONG_DAN_NHIEU_QUAN.md)
- Đăng nhập OTP, thiết bị nhân viên: [`supabase-auth-setup.md`](supabase-auth-setup.md). Google/Facebook: [`dang-nhap-google-facebook.md`](dang-nhap-google-facebook.md)

---

## 9. Tài liệu liên quan

| Tài liệu | Nội dung |
|---|---|
| [`decisions.md`](decisions.md) | Các quyết định thiết kế và lý do |
| [`audit.md`](audit.md) | Lịch sử kiểm tra, phần còn thiếu |
| [`kho-v2.md`](kho-v2.md) | Thiết kế module kho |
| [`du-lieu-mau.md`](du-lieu-mau.md) | Dữ liệu mẫu |
| [`../DESIGN.md`](../DESIGN.md) | Quy tắc giao diện |
| [`../PRODUCT.md`](../PRODUCT.md) | Mô tả sản phẩm |
| [`../CONTRIBUTING.md`](../CONTRIBUTING.md) | Quy tắc làm việc nhóm |

---

## 10. Nguyên tắc bảo trì

1. Không xóa file chỉ vì không thấy import. Kiểm tra điểm vào (`main*.dart`), `part of`, test, script và tài liệu trước.
2. Không viết công thức nghiệp vụ trong app nếu nó đã có (hoặc nên có) ở database.
3. Mỗi PR đổi cấu trúc thì sửa tài liệu này. Một tài liệu cũ sai còn tệ hơn không có tài liệu.
4. Dọn dần chỗ trùng `core/design` với `core/theme` + `core/widgets`: chuyển màn hình sang `core/design/`, và chỉ xóa file cũ khi không còn chỗ nào import.
