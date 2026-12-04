import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/application/load_phase.dart';
import '../../../core/errors/failure_messages.dart';
import '../../../core/format.dart';
import '../../../core/telemetry/telemetry_repository.dart';
import '../../../core/motion.dart';
import '../../../core/design/skeleton_box.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/fore_button.dart';
import '../../../core/widgets/fore_card.dart';
import '../../../core/widgets/ops_icon.dart';
import '../../../core/widgets/fore_sheet.dart';
import '../../../core/widgets/money_field.dart';
import '../../../core/widgets/notify.dart';
import '../../../core/widgets/pill_segmented.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/tile_grid.dart';
import '../application/bill_controller.dart';
import '../domain/sales_models.dart';
import '../domain/sales_repository.dart';
import '../../../core/widgets/lazy_list_view.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/domain/auth_models.dart';

part 'bill_menu_tab.dart';
part 'bill_lines_tab.dart';
part 'bill_payment_forms.dart';

/// Gọi món, xem bill, giảm giá, hủy và thanh toán cho MỘT bill (bàn hoặc đơn mang đi).
/// Hai tab: "Gọi món" (chọn vào giỏ, chưa gửi) và "Bill" (các dòng đã gọi, giảm giá, tổng tiền).
class BillScreen extends StatefulWidget {
  const BillScreen({
    super.key,
    required this.repository,
    required this.billId,
    required this.servingLabel,
    this.liveUpdates,
  });

  final SalesRepository repository;
  final String billId;
  final String servingLabel;

  /// Realtime: tập mã bill vừa đổi ở máy khác (`null` = tải lại mọi bill, ví dụ vừa kết nối lại).
  final Stream<Set<String>?>? liveUpdates;

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  late final BillController _c = BillController(
      widget.repository, widget.billId,
      telemetry: context.read<TelemetryRepository?>() ??
          const NoopTelemetryRepository())
    ..load();
  int _tab = 0;
  StreamSubscription<Set<String>?>? _live;

  @override
  void initState() {
    super.initState();
    _live = widget.liveUpdates?.listen((ids) {
      // Bill này vừa đổi ở máy khác: tải lại (giữ nguyên giỏ món chưa gửi).
      // Đang thao tác thì bỏ qua: thao tác xong tự tải lại.
      if (ids == null || ids.contains(widget.billId)) _c.refreshFromRemote();
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    _c.dispose();
    super.dispose();
  }

  Future<void> _submitCart() async {
    final portions = _c.cartPortions;
    final ok = await guarded(context, _c.submitCart);
    if (ok == true && mounted) {
      setState(() => _tab = 1);
      showNotice(context,
          'Đã thêm ${formatServings(portions, widget.servingLabel)} vào bill.');
    }
  }

  Future<void> _pay() async {
    final bill = _c.bill;
    if (bill == null) return;
    final method = await showForeSheet<PaymentMethod>(
      context,
      title: 'Thanh toán',
      subtitle:
          '${bill.title} · ${formatServings(bill.portions, widget.servingLabel)}',
      builder: (_) => _PayForm(amount: bill.payable),
    );
    if (method == null || !mounted) return;
    // Gửi kèm số tiền vừa hiện trong bảng thanh toán: bill đổi ở máy khác thì database từ chối.
    final total =
        await guarded(context, () => _c.pay(method, expected: bill.payable));
    if (total != null && mounted) {
      showNotice(context, 'Đã thu ${formatVnd(total)} · ${method.label}');
      Navigator.of(context).pop();
    }
  }

  Future<void> _voidLine(BillLine line) async {
    final reason = await askReason(
      context,
      title: 'Bỏ món',
      subtitle:
          '${line.qty} × ${line.itemName} (${line.sizeName}). Bỏ món cần có lý do và được lưu lại.',
      confirmLabel: 'Bỏ món',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    await guarded(context, () => _c.voidLine(line.id, reason));
  }

  Future<void> _discount() async {
    final bill = _c.bill;
    if (bill == null) return;
    final result = await showForeSheet<_DiscountResult>(
      context,
      title: 'Giảm giá',
      subtitle:
          'Tối đa ${formatVnd(bill.subtotal)}. Giảm giá cần có lý do và được lưu lại.',
      builder: (_) => _DiscountForm(current: bill.discount, max: bill.subtotal),
    );
    if (result == null || !mounted) return;
    await guarded(context, () => _c.setDiscount(result.amount, result.reason));
  }

  Future<void> _cancelBill() async {
    final reason = await askReason(
      context,
      title: 'Hủy bill',
      subtitle: 'Bill sẽ đóng lại, không thu tiền. Cần có lý do.',
      confirmLabel: 'Hủy bill',
      destructive: true,
    );
    if (reason == null || !mounted) return;
    final ok = await guarded(context, () => _c.cancelBill(reason));
    if (ok == true && mounted) {
      showNotice(context, 'Đã hủy bill.');
      Navigator.of(context).pop();
    }
  }

  Future<void> _moveOrMerge() async {
    final bill = _c.bill;
    if (bill == null || !bill.isOpen || bill.type != BillType.dineIn) return;
    final slots = await guarded(context, widget.repository.tableMap);
    if (slots == null) return;
    if (!mounted) return;
    final target = await showModalBottomSheet<TableSlot>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
        const ListTile(
            title: Text('Chọn bàn'),
            subtitle: Text('Bàn trống để chuyển · bàn đang dùng để gộp bill')),
        for (final slot in slots.where((s) => s.tableId != bill.tableId))
          ListTile(
            leading: Icon(slot.isBusy ? Icons.merge_type : Icons.swap_horiz),
            title: Text(slot.tableName),
            subtitle: Text(slot.isBusy
                ? 'Gộp vào bill ${formatBillNo(slot.billNo ?? 0)}'
                : '${slot.areaName} · Bàn trống'),
            onTap: () => Navigator.of(ctx).pop(slot),
          ),
      ])),
    );
    if (target == null || !mounted) return;
    if (target.isBusy) {
      final ok = await guarded(context, () => _c.mergeBills(target.billId!));
      if (ok == true && mounted) {
        showNotice(context, 'Đã gộp vào bill ${formatBillNo(target.billNo!)}.');
        Navigator.of(context).pop();
      }
    } else {
      final ok = await guarded(context, () => _c.moveTable(target.tableId));
      if (ok == true && mounted)
        showNotice(context, 'Đã chuyển sang ${target.tableName}.');
    }
  }

  Future<void> _splitLine(BillLine line) async {
    final qty = TextEditingController(text: '1');
    final amount = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text('Tách ${line.itemName}'),
              content: TextField(
                  controller: qty,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: 'Số lượng (tối đa ${line.qty})')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () {
                      final n = int.tryParse(qty.text);
                      if (n != null && n > 0 && n <= line.qty)
                        Navigator.pop(ctx, n);
                    },
                    child: const Text('Tách'))
              ],
            ));
    qty.dispose();
    if (amount == null || !mounted) return;
    final id =
        await guarded(context, () => _c.splitToTakeaway({line.id: amount}));
    if (id != null && mounted)
      showNotice(context, 'Đã tách $amount món sang đơn mang đi.');
  }

  Future<void> _chooseSplitLine() async {
    final lines = _c.bill?.activeLines ?? const <BillLine>[];
    if (lines.isEmpty) return;
    final line = await showModalBottomSheet<BillLine>(
      context: context,
      builder: (ctx) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('Chọn món cần tách')),
        for (final item in lines)
          ListTile(
              title: Text(item.itemName),
              subtitle: Text('${item.sizeName} · ${item.qty} phần'),
              onTap: () => Navigator.pop(ctx, item)),
      ])),
    );
    if (line != null && mounted) await _splitLine(line);
  }

  Future<void> _attachCustomer() async {
    final phone = TextEditingController();
    final name = TextEditingController();
    final values = await showDialog<List<String>>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Khách hàng thân thiết'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'Số điện thoại')),
                TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                        labelText: 'Tên (không bắt buộc)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () =>
                        Navigator.pop(ctx, [phone.text, name.text]),
                    child: const Text('Lưu khách'))
              ],
            ));
    phone.dispose();
    name.dispose();
    if (values == null || !mounted) return;
    final ok =
        await guarded(context, () => _c.attachCustomer(values[0], values[1]));
    if (ok == true && mounted)
      showNotice(context, 'Đã gắn khách hàng vào bill.');
  }

  Future<void> _redeemPoints() async {
    final customer = _c.bill?.customer;
    if (customer == null || customer.points <= 0) return;
    final ctl = TextEditingController(text: '${customer.points}');
    final points = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Đổi điểm'),
              content: TextField(
                  controller: ctl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: 'Số điểm · còn ${customer.points}',
                      helperText: '100 điểm giảm 10.000đ')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () {
                      final n = int.tryParse(ctl.text);
                      if (n != null && n > 0 && n <= customer.points)
                        Navigator.pop(ctx, n);
                    },
                    child: const Text('Áp dụng'))
              ],
            ));
    ctl.dispose();
    if (points == null || !mounted) return;
    final ok = await guarded(context, () => _c.redeemPoints(points));
    if (ok == true && mounted) showNotice(context, 'Đã đổi $points điểm.');
  }

  Future<void> _applyVoucher() async {
    final ctl = TextEditingController();
    final code = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Dùng voucher'),
              content: TextField(
                  controller: ctl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Mã voucher')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, ctl.text),
                    child: const Text('Áp dụng'))
              ],
            ));
    ctl.dispose();
    if (code == null || !mounted) return;
    final ok = await guarded(context, () => _c.applyVoucher(code));
    if (ok == true && mounted) showNotice(context, 'Đã áp dụng voucher.');
  }

  Future<void> _issueVoucher() async {
    final customer = _c.bill?.customer;
    if (customer == null) return;
    final code = TextEditingController();
    final discount = TextEditingController(text: '10000');
    final values = await showDialog<List<String>>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text('Tạo voucher · ${customer.phone}'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Mã voucher')),
                TextField(
                    controller: discount,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Mức giảm (đ)')),
                const Text('Voucher có hiệu lực 30 ngày.',
                    style: TextStyle(fontSize: 12)),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () =>
                        Navigator.pop(ctx, [code.text, discount.text]),
                    child: const Text('Tạo'))
              ],
            ));
    code.dispose();
    discount.dispose();
    if (values == null || !mounted) return;
    final amount = int.tryParse(values[1]);
    if (amount == null || amount <= 0) return;
    final ok = await guarded(
        context, () => _c.issueVoucher(customer.phone, values[0], amount));
    if (ok == true && mounted)
      showNotice(context, 'Đã tạo voucher ${values[0].toUpperCase()}.');
  }

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bỏ món đang chọn?'),
        content: const Text('Các món chưa thêm vào bill sẽ mất.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Ở lại')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Bỏ và thoát')),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _c,
        builder: (context, _) => PopScope(
          canPop: _c.cart.isEmpty,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (await _confirmLeave() && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: Column(
              children: [
                _BillHeader(
                  title: _c.bill?.title ?? 'Bill',
                  subtitle: _subtitle(),
                  onBack: () => Navigator.of(context).maybePop(),
                  onCancel: _c.isOpen ? _cancelBill : null,
                ),
                Expanded(child: _body()),
                if (_c.bill != null) _bottomBar(),
              ],
            ),
          ),
        ),
      );

  String _subtitle() {
    final b = _c.bill;
    if (b == null) return '';
    final parts = <String>[
      if (b.areaName != null) b.areaName!,
      if (b.guests != null) '${b.guests} khách',
      'mở ${formatClock(b.openedAt)}',
      formatBillNo(b.billNo),
    ];
    return parts.join(' · ');
  }

  Widget _body() {
    if (_c.phase == LoadPhase.loading && _c.bill == null) {
      return const _BillLoadingState();
    }
    if (_c.phase == LoadPhase.error) {
      return ErrorRetry(
        message: _c.failure?.userMessage ?? 'Không tải được bill.',
        onRetry: _c.load,
      );
    }
    final bill = _c.bill!;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: _Segmented(
            labels: ['Gọi món', 'Bill (${bill.portions})'],
            selected: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        if (bill.isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: bill.customer == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                        onPressed: _attachCustomer,
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('Thêm khách bằng số điện thoại')))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        Text(
                            '${bill.customer!.name.isEmpty ? bill.customer!.phone : bill.customer!.name} · ${bill.customer!.points} điểm',
                            style: AppTextStyles.captionStrong),
                        Wrap(spacing: 4, children: [
                          TextButton(
                              onPressed: _redeemPoints,
                              child: const Text('Đổi điểm')),
                          TextButton(
                              onPressed: _applyVoucher,
                              child: const Text('Voucher')),
                          if (context.read<SessionController?>()?.state
                              case SessionReady(:final profile)
                              when profile.role == StaffRole.owner)
                            TextButton(
                                onPressed: _issueVoucher,
                                child: const Text('Tạo voucher')),
                          TextButton(
                              onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                          title: Text(
                                              'Lịch sử · ${bill.customer!.phone}'),
                                          content: SizedBox(
                                              width: 320,
                                              height: 360,
                                              child: bill.customer!.history.isEmpty
                                                  ? const Text(
                                                      'Chưa có hóa đơn đã thanh toán.')
                                                  : ListView(children: [
                                                      for (final h in bill
                                                          .customer!.history)
                                                        ListTile(
                                                            title: Text(
                                                                'Bill #${h['bill_no']}'),
                                                            subtitle: Text(
                                                                '${h['paid_at']}'),
                                                            trailing: Text(formatVnd((h[
                                                                            'total']
                                                                        as num?)
                                                                    ?.toInt() ??
                                                                0)))
                                                    ])),
                                          actions: [
                                            TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: const Text('Đóng'))
                                          ])),
                              child: const Text('Lịch sử')),
                        ]),
                      ]),
          ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.of(context, const Duration(milliseconds: 200)),
            child: _tab == 0
                ? _MenuTab(key: const ValueKey('menu'), controller: _c)
                : _LinesTab(
                    key: const ValueKey('lines'),
                    controller: _c,
                    servingLabel: widget.servingLabel,
                    onVoid: _voidLine,
                    onDiscount: _discount,
                    onMoveOrMerge: _moveOrMerge,
                    onSplit: _chooseSplitLine,
                    onGoMenu: () => setState(() => _tab = 0),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _bottomBar() {
    final bill = _c.bill!;
    final Widget action;
    if (!bill.isOpen) {
      final text = bill.status == BillStatus.paid
          ? 'Đã thanh toán · ${bill.paymentMethod == 'transfer' ? 'Chuyển khoản' : 'Tiền mặt'} · ${formatVnd(bill.payable)}'
          : 'Bill đã hủy';
      action = Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(text,
            textAlign: TextAlign.center, style: AppTextStyles.bodyStrong),
      );
    } else if (_c.cartPortions > 0) {
      action = ForeButton(
        label:
            'Thêm ${formatServings(_c.cartPortions, widget.servingLabel)} · ${formatVnd(_c.cartTotal)}',
        icon: Icons.add_shopping_cart_rounded,
        onPressed: _c.busy ? null : _submitCart,
      );
    } else {
      action = ForeButton(
        label: _c.canPay
            ? 'Thanh toán · ${formatVnd(bill.payable)}'
            : 'Chọn món để bắt đầu',
        onPressed: _c.canPay && !_c.busy ? _pay : null,
      );
    }
    // Thanh đáy cố định: một nút chính viên thuốc mù tạt, bóng nhẹ phía trên.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.cardBorder)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowMedium.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12), child: action),
      ),
    );
  }
}
