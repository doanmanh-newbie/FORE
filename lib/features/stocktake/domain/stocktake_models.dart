import '../../../core/data/json_row.dart';

enum CountKind {
  open('open', 'Đầu ca'),
  close('close', 'Cuối ca');

  const CountKind(this.wire, this.label);

  final String wire;
  final String label;
}

/// Một dòng của phiếu kiểm kê: cờ `counted` (ca này đã đếm chưa) và số đếm gần nhất
/// (`lastQty`, `lastAt`) để bấm "Dùng lại" thay vì đếm lại thứ không đổi.
class CountItem {
  const CountItem({
    required this.id,
    required this.name,
    required this.unit,
    required this.important,
    required this.weekly,
    required this.group,
    required this.counted,
    this.lastQty,
    this.lastAt,
  });

  factory CountItem.fromRow(Map<String, dynamic> row) => CountItem(
        id: row.str('ingredient_id'),
        name: row.str('name'),
        unit: row.str('unit'),
        important: row.str('importance') == 'important',
        weekly: row.flag('weekly_check'),
        group: row.strOrNull('group_name'),
        counted: row.flag('counted'),
        lastQty: row.intOrNull('last_qty'),
        lastAt: row.timeOrNull('last_at')?.toLocal(),
      );

  final String id;
  final String name;
  final String unit;
  final bool important;

  /// Nguyên liệu chỉ kiểm theo tuần: không bắt buộc đếm lúc cuối ca.
  final bool weekly;
  final String? group;
  final bool counted;

  /// Số đếm gần nhất (đơn vị gốc) và lúc đếm; `null` nếu chưa từng đếm.
  final int? lastQty;
  final DateTime? lastAt;

  /// Đơn vị hiển thị: `piece` là "cái"; `ml`, `g` giữ nguyên.
  String get unitLabel => unit == 'piece' ? 'cái' : unit;

  CountItem markCounted() => CountItem(
        id: id,
        name: name,
        unit: unit,
        important: important,
        weekly: weekly,
        group: group,
        counted: true,
        lastQty: lastQty,
        lastAt: lastAt,
      );
}
