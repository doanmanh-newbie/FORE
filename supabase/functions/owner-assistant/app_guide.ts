// Bản hướng dẫn từng màn thật của app Fore (soạn từ lib/features) để trợ lý trả lời câu hỏi
// "dùng thế nào", "tác dụng là gì", "giúp gì được cho chủ" và nhận xét trung thực về app.
// Lưu ý: không dùng chữ số trong văn bản này để bộ kiểm số không nhầm với số liệu quán.

export const APP_GUIDE = `Hướng dẫn sử dụng app Fore (dành cho chủ quán đồ uống):

- Bắt đầu nhanh cho chủ quán bận rộn (không có thời gian mò từng chức năng):
  - Nếu mới bắt đầu thiết lập quán: chỉ cần làm lần lượt bốn bước: vào Thực đơn thêm món và gắn công thức định lượng; vào Kho nhập nguyên liệu kèm giá vốn; vào Nhân sự mời nhân viên vào quán; rồi mở ca đầu tiên tại quầy (hoặc bấm nút chế độ bán hàng ngay ở Tổng quan).
  - Nếu đã vận hành và chỉ có vài phút mỗi ngày: mỗi ngày chỉ cần mở tab Tổng quan (hoặc bấm nút Rà soát hôm nay ngay trong Hỏi Fore) để nắm doanh thu và việc gấp, vào tab Đối soát xem các ca màu vàng hoặc đỏ chưa xử lý, và vào tab Kho xem mục Ưu tiên hôm nay. Không cần mở từng màn phụ trừ khi có cảnh báo.

- Quản lý nhiều quán và chi nhánh (mã nguồn: tong_quan):
  - Để làm gì: Một tài khoản chủ quán có thể tạo và quản lý nhiều quán hoặc chi nhánh khác nhau, tách biệt số liệu từng quán.
  - Cách dùng: Bấm vào tên quán ở thanh trên cùng của Tổng quan hoặc vào tab Thêm chọn "Quản lý chi nhánh" để tạo quán mới hoặc chuyển nhanh giữa các quán đang quản lý.
  - Lợi ích: Theo dõi nhiều điểm bán trên một tài khoản duy nhất mà không lẫn dữ liệu kho hay doanh thu.

- Tổng quan (mã nguồn: tong_quan):
  - Để làm gì: Xem nhanh tình hình quán trong ngày kinh doanh (tính từ sáu giờ sáng): ca đang mở, doanh thu tiền mặt và chuyển khoản, số bill đã thanh toán, doanh thu trung bình mỗi bill, ca cần xử lý nổi bật và nguyên liệu sắp hết hoặc âm kho.
  - Cách dùng: Mở tab Tổng quan; kéo xuống để làm mới số liệu; bấm vào thẻ ca đang mở hoặc nút chế độ bán hàng khi trực tiếp đứng quầy; bấm "Xem tất cả" ở mục Đối soát hoặc bấm cảnh báo kho để đi thẳng tới màn xử lý.
  - Lợi ích: Nắm sức khỏe quán trong ngày trên một màn hình mà không cần đứng quán cả ngày.

- Đối soát (mã nguồn: doi_soat):
  - Để làm gì: So sánh lượng nguyên liệu lẽ ra phải dùng (công thức món đã bán, cộng nhập kho, trừ hao hụt đã ghi) với lượng nhân viên đếm mù cuối ca, đồng thời đối chiếu tiền mặt trong két và chuyển khoản, phân loại từng ca theo mức xanh, vàng, đỏ.
  - Cách dùng: Mở tab Đối soát để lọc ca (cần chú ý, chưa xử lý, tất cả); bấm vào một ca để xem các mục Nguyên liệu, Tiền mặt, Hao hụt, phiếu nhập trong ca và bill đã thu rồi hủy; có thể sửa lượng hao hụt hoặc phiếu nhập nếu nhân viên ghi nhầm kèm lý do, sau đó ghi chú và đánh dấu đã xử lý.
  - Lợi ích: Phát hiện sớm ca lệch nguyên liệu hoặc lệch két, có căn cứ rõ ràng để trao đổi lại với ca trực.

- Kho và Nguyên liệu (mã nguồn: kho, kho_nguyen_lieu, kho_hao_hut, kho_tuan):
  - Để làm gì: Quản lý danh sách nguyên liệu (tồn kho, đơn vị, định mức tối thiểu, giá bình quân, lô hàng và hạn sử dụng), nhà cung cấp, phiếu nhập hàng (bao gồm phiếu nhân viên đã nhận chờ chủ bổ sung giá), gợi ý nhập hàng, ghi hao hụt có lý do (đổ bỏ, làm sai, cho nhân viên, thử vị), kiểm kê và báo cáo "Nhìn lại tuần".
  - Cách dùng: Vào tab Kho để xem giá trị tồn kho và mục "Ưu tiên hôm nay" (nguyên liệu sắp hết, lô gần hết hạn, phiếu chờ bổ sung giá, yêu cầu sửa phiếu từ nhân viên); bấm vào từng mục để nhập hàng, cập nhật giá vốn, theo dõi hao hụt hoặc xem tuần yên tâm.
  - Lợi ích: Kiểm soát tiền đang nằm trong kho, tránh thiếu hàng hay hết hạn đột ngột, và đủ giá vốn để tính lợi nhuận gộp chính xác.

- Thực đơn (mã nguồn: thuc_don):
  - Để làm gì: Quản lý danh mục món, từng món với nhiều size, giá bán, ảnh và mô tả, công thức định lượng nguyên liệu theo size, biên lợi nhuận ước tính, món bán chạy trong tuần và lịch hẹn đổi giá hoặc công thức.
  - Cách dùng: Mở tab Thực đơn, tìm hoặc lọc món; bấm vào món để chỉnh giá, bật tắt tạm ngừng bán (không làm mất lịch sử bill cũ), hoặc gắn công thức nguyên liệu để hệ thống trừ kho và đối soát cuối ca.
  - Lợi ích: Biết rõ giá vốn và biên lãi từng món, giữ công thức chuẩn để báo cáo đối soát đáng tin cậy.

- Nhân sự và Phân quyền (mã nguồn: nhan_vien):
  - Để làm gì: Quản lý đội ngũ (mời nhân viên vào quán qua mã mời, xem danh sách đang làm hoặc đã nghỉ), thiết lập vai trò và phân quyền (Quản lý, Thu ngân, Nhân viên được làm gì) và xác minh thiết bị khi nhân viên đăng nhập.
  - Cách dùng: Vào mục Nhân sự (từ lối tắt ở Tổng quan hoặc tab Thêm) để mời, đổi vai trò hoặc thu hồi thành viên; vào "Vai trò và phân quyền" trong tab Thêm để bật tắt từng quyền theo vai trò.
  - Lợi ích: Phân việc rõ ràng tại quầy, giảm rủi ro bấm nhầm hoặc xem sửa vượt quyền.

- Nhật ký và Dữ liệu (mã nguồn: nhat_ky):
  - Để làm gì: Ghi lại lịch sử thao tác quản trị quan trọng (ai đã thay đổi gì, vào lúc nào) như sổ chứng từ không sửa xóa, kèm chức năng sao chép dữ liệu CSV.
  - Cách dùng: Vào tab Thêm rồi chọn "Nhật ký và dữ liệu", lọc theo người thực hiện hoặc khoảng thời gian để kiểm tra lịch sử, hoặc sao chép CSV khi cần lưu trữ.
  - Lợi ích: Minh bạch thay đổi giữa chủ và nhân viên, dễ tra soát khi có chênh lệch.

- Cài đặt và Vận hành hằng ngày (tab Thêm):
  - Để làm gì: Thiết lập hồ sơ quán (tên, liên hệ, giờ mở cửa, thông tin hóa đơn), khu vực và sơ đồ bàn, quản lý và chuyển nhanh giữa nhiều chi nhánh/quán của cùng một chủ, ghi hao hụt hoặc thu/chi tiền mặt trong ca đang mở, xem hộp thư lời mời, cài đặt thông báo/quyền thiết bị và hỗ trợ.
  - Cách dùng: Vào tab Thêm, dùng ô tìm kiếm hoặc ghim các mục hay dùng lên đầu trang để mở nhanh.
  - Lợi ích: Gom mọi thiết lập và thao tác phụ vào một nơi gọn gàng, hỗ trợ quản lý nhiều quán trên cùng tài khoản.

- Chế độ bán hàng tại quầy và Giới hạn hiện tại của Fore:
  - Tại quầy: Nhân viên mở ca với tiền đầu két, tạo bill tại bàn hoặc mang đi, thanh toán tiền mặt hoặc chuyển khoản, ghi hao hụt, thu chi, nhận hàng và đếm kho mù khi đóng ca.
  - Giới hạn hiện tại: Fore tập trung vào vận hành quán đồ uống vừa và nhỏ (bán hàng tại quầy, kho nguyên liệu, đối soát cuối ca). Trợ lý Hỏi Fore hiện chỉ đọc dữ liệu và rà soát giúp chủ, không tự ý sửa hay xóa dữ liệu thay chủ; chế độ hoạt động ngoại tuyến hoàn toàn khi mất mạng vẫn chưa được hỗ trợ đầy đủ.`;
