import 'sales_models.dart';

/// Mọi thao tác bán hàng. Số tiền và quy tắc do database quyết định; app chỉ gọi và hiển thị.
abstract interface class SalesRepository {
  Future<List<TableSlot>> tableMap();

  Future<List<TakeawayOrder>> takeawayOrders();

  Future<List<MenuItemEntry>> menu();

  Future<BillView> bill(String billId);

  /// Mở bill mới. Ăn tại quán cần `tableId`; mang đi thì để `null`. Trả mã bill.
  Future<String> openBill(
      {String? tableId, required BillType type, int? guests});

  Future<void> addLine(String billId, String sizeId, int qty);

  Future<void> voidLine(String lineId, String reason);

  Future<void> setDiscount(String billId, int discount, String reason);

  Future<void> cancelOpenBill(String billId, String reason);

  /// Hủy bill nếu nó còn mở và chưa có món nào (thoát bill mà không gọi món).
  /// Trả `true` nếu đã hủy; bill đã có món hoặc đã đóng thì giữ nguyên, trả `false`.
  Future<bool> discardEmptyBill(String billId);

  /// Thu tiền và chốt bill. Trả số tiền đã thu.
  /// `expected` = số tiền thu ngân đang thấy; database từ chối (`BILL_CHANGED`) nếu tổng đã đổi.
  Future<int> pay(String billId, PaymentMethod method, {int? expected});

  Future<void> markPrepDone(String billId);

  Future<void> moveTable(String billId, String tableId);

  Future<void> mergeBills(String sourceBillId, String targetBillId);

  Future<String> splitToTakeaway(
      String billId, Map<String, int> lineQuantities);

  Future<void> attachCustomer(String billId, String phone, String name);

  Future<void> redeemPoints(String billId, int points);

  Future<void> applyVoucher(String billId, String code);

  Future<void> issueVoucher(String phone, String code, int discount);

  Future<List<PaidBill>> paidBills();

  /// Hủy bill đã thu, cần PIN chủ. Trả 'OK', 'WRONG_PIN' hoặc 'PIN_LOCKED'.
  Future<String> cancelPaidBill(String billId, String ownerPin, String reason);
}
