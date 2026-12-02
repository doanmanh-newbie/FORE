import '../../../core/application/action_notifier.dart';
import '../../../core/errors/app_failure.dart';
import '../../assistant/domain/assistant_models.dart';
import '../domain/kho_models.dart';
import '../domain/kho_repository.dart';

/// Soạn phiếu nhập nhiều dòng. Chủ nhập giá; nhân viên chỉ ghi đúng lượng nhận (không có giá).
class PoFormController extends ActionNotifier {
  PoFormController(this._repo, {required this.isOwner, PoDetail? existing})
      : _id = existing?.id,
        code = existing?.code,
        supplierId = existing?.supplierId,
        note = existing?.note ?? '',
        vatIncluded = existing?.vatIncluded ?? true,
        shippingFee = existing?.shippingFee ?? 0,
        lines = List.of(existing?.lines ?? const []);

  final KhoRepository _repo;
  final bool isOwner;

  String? _id;
  String? code;
  String? supplierId;
  String note;
  bool vatIncluded;
  int shippingFee;
  List<PoLine> lines;
  DateTime? savedAt;

  String? get id => _id;

  void setSupplier(String? id) {
    supplierId = id;
    notify();
  }

  void setNote(String v) => note = v;

  void setVat(bool v) {
    vatIncluded = v;
    notify();
  }

  void setShipping(int v) {
    shippingFee = v;
    notify();
  }

  void addLine(PickerItem item, {int qty = 0}) {
    if (lines.any((l) => l.ingredientId == item.id)) return;
    lines = [
      ...lines,
      PoLine(ingredientId: item.id, name: item.name, unit: item.unit, qty: qty),
    ];
    notify();
  }

  void updateLine(int index, PoLine line) {
    lines = [...lines]..[index] = line;
    notify();
  }

  void removeLine(int index) {
    lines = [...lines]..removeAt(index);
    notify();
  }

  /// Điền nháp phiếu nhập từ kết quả AI đọc ảnh hóa đơn (chủ kiểm tra trước khi lưu).
  ({int matched, List<String> unmatched}) applyOcrResult({
    required List<PickerItem> picker,
    required InvoiceOcrResult ocr,
    List<SupplierOption> suppliers = const [],
  }) {
    var matched = 0;
    final unmatched = <String>[];
    final next = [...lines];
    final fromThisInvoice = <String>{};

    for (final row in ocr.lines) {
      if (row.qty <= 0) continue;
      PickerItem? item;
      if (row.ingredientId != null) {
        item = picker.where((p) => p.id == row.ingredientId).firstOrNull;
      }
      item ??= picker
          .where((p) =>
              p.name.trim().toLowerCase() == row.rawName.trim().toLowerCase())
          .firstOrNull;
      if (item == null) {
        unmatched.add(row.rawName);
        continue;
      }
      matched++;
      final price = isOwner ? row.unitPrice?.toDouble() : null;
      final existingIndex = next.indexWhere((l) => l.ingredientId == item!.id);
      if (existingIndex >= 0) {
        final cur = next[existingIndex];
        if (fromThisInvoice.contains(item.id)) {
          // Hóa đơn có 2 dòng cùng nguyên liệu (2 lô, 2 mức giá): cộng dồn số lượng,
          // giá lấy bình quân theo số lượng để tổng tiền vẫn đúng.
          final qty = cur.qty + row.qty;
          final cp = cur.unitPrice;
          next[existingIndex] = cur.copyWith(
            qty: qty,
            unitPrice: price != null && cp != null
                ? (cp * cur.qty + price * row.qty) / qty
                : (price ?? cp),
          );
        } else {
          // Dòng nhập tay từ trước: số trên hóa đơn thay số cũ.
          next[existingIndex] = cur.copyWith(
            qty: row.qty,
            unitPrice: price ?? cur.unitPrice,
          );
        }
      } else {
        next.add(PoLine(
          ingredientId: item.id,
          name: item.name,
          unit: item.unit,
          qty: row.qty,
          unitPrice: price,
        ));
      }
      fromThisInvoice.add(item.id);
    }
    lines = next;

    final needle = ocr.supplierName?.trim().toLowerCase() ?? '';
    // Tên rỗng / quá ngắn thì `contains` khớp mọi nhà cung cấp: không tự chọn.
    if (supplierId == null && needle.length >= 3) {
      final sup = suppliers.where((s) {
        final name = s.name.trim().toLowerCase();
        return name.length >= 3 &&
            (name.contains(needle) || needle.contains(name));
      }).firstOrNull;
      if (sup != null) supplierId = sup.id;
    }
    if (isOwner && ocr.shippingFee > 0 && shippingFee == 0) {
      shippingFee = ocr.shippingFee;
    }
    if (note.trim().isEmpty && ocr.note != null && ocr.note!.trim().isNotEmpty) {
      note = ocr.note!.trim();
    }
    notify();
    return (matched: matched, unmatched: unmatched);
  }

  /// Dòng đã điền đủ để ghi vào kho (số lượng > 0; chủ cần thêm giá).
  bool lineReady(PoLine l) => l.qty > 0 && (!isOwner || l.unitPrice != null);

  bool get allReady => lines.isNotEmpty && lines.every(lineReady);

  int? get linesTotal {
    if (!isOwner || lines.any((l) => l.unitPrice == null)) return null;
    return lines.fold<int>(0, (a, l) => a + l.lineTotal!);
  }

  int? get grandTotal => linesTotal == null ? null : linesTotal! + shippingFee;

  bool get canConfirm => !busy && supplierId != null && allReady;

  bool get canSaveDraft => !busy && lines.isNotEmpty;

  PoDraft _draft() => PoDraft(
        supplierId: supplierId,
        note: note.trim().isEmpty ? null : note.trim(),
        vatIncluded: vatIncluded,
        shippingFee: isOwner ? shippingFee : 0,
        lines: [for (final l in lines) l.copyWith()],
      );

  Future<PoDetail?> _save({required bool confirm}) async {
    if (lines.isEmpty) throw const DatabaseFailure('LINES_REQUIRED');
    if (confirm && supplierId == null) {
      throw const DatabaseFailure('SUPPLIER_REQUIRED');
    }
    if (confirm && !allReady) {
      throw DatabaseFailure(isOwner ? 'PRICE_REQUIRED' : 'QTY_INVALID');
    }
    return runAction<PoDetail>(() async {
      final saved = await _repo.saveOrder(_id, _draft(),
          confirm: confirm, withPrice: isOwner);
      _id = saved.id;
      code = saved.code;
      savedAt = DateTime.now();
      return saved;
    });
  }

  Future<PoDetail?> saveDraft() => _save(confirm: false);

  Future<PoDetail?> confirm() => _save(confirm: true);

  /// Lưu nháp rồi lấy tác động giá (chỉ chủ).
  Future<PoImpact?> previewImpact() async {
    final saved = await saveDraft();
    if (saved == null) return null;
    return runAction<PoImpact>(() => _repo.orderImpact(saved.id));
  }
}
