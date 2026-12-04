import '../../../core/data/json_row.dart';
import '../../../core/data/rpc_client.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/sales_models.dart';
import '../domain/sales_repository.dart';

class RpcSalesRepository implements SalesRepository {
  RpcSalesRepository(this._rpc);

  final RpcClient _rpc;

  @override
  Future<List<TableSlot>> tableMap() => _parse(() async => [
        for (final r in asRows(await _rpc.call('table_map')))
          TableSlot.fromRow(r),
      ]);

  @override
  Future<List<TakeawayOrder>> takeawayOrders() => _parse(() async => [
        for (final r in asRows(await _rpc.call('takeaway_orders')))
          TakeawayOrder.fromRow(r),
      ]);

  @override
  Future<List<MenuItemEntry>> menu() => _parse(
      () async => groupMenuRows(asRows(await _rpc.call('menu_for_sale'))));

  @override
  Future<BillView> bill(String billId) => _parse(() async => BillView.fromJson(
      asObject(await _rpc.call('bill_detail', {'p_bill': billId}))));

  @override
  Future<String> openBill(
          {String? tableId, required BillType type, int? guests}) =>
      _parse(() async {
        final id = await _rpc.call('open_bill', {
          'p_table': tableId,
          'p_type': type.wire,
          'p_guests': guests,
        });
        if (id is! String) {
          throw FormatException('open_bill cần trả mã bill, nhận: $id');
        }
        return id;
      });

  @override
  Future<void> addLine(String billId, String sizeId, int qty) async {
    await _rpc.call(
        'add_bill_line', {'p_bill': billId, 'p_size': sizeId, 'p_qty': qty});
  }

  @override
  Future<void> voidLine(String lineId, String reason) async {
    await _rpc.call('void_bill_line', {'p_line': lineId, 'p_reason': reason});
  }

  @override
  Future<void> setDiscount(String billId, int discount, String reason) async {
    await _rpc.call('set_bill_discount', {
      'p_bill': billId,
      'p_discount': discount,
      'p_reason': reason,
    });
  }

  @override
  Future<void> cancelOpenBill(String billId, String reason) async {
    await _rpc.call('cancel_open_bill', {'p_bill': billId, 'p_reason': reason});
  }

  @override
  Future<bool> discardEmptyBill(String billId) async =>
      await _rpc.call('discard_empty_bill', {'p_bill': billId}) == true;

  @override
  Future<int> pay(String billId, PaymentMethod method, {int? expected}) =>
      _parse(() async {
        final total = await _rpc.call('pay_bill', {
          'p_bill': billId,
          'p_method': method.wire,
          if (expected != null) 'p_expected': expected,
        });
        if (total is! int) {
          throw FormatException('pay_bill cần trả số tiền, nhận: $total');
        }
        return total;
      });

  @override
  Future<void> markPrepDone(String billId) async {
    await _rpc.call('mark_prep_done', {'p_bill': billId});
  }

  @override
  Future<void> moveTable(String billId, String tableId) async {
    await _rpc.call('bill_move_table', {'p_bill': billId, 'p_table': tableId});
  }

  @override
  Future<void> mergeBills(String sourceBillId, String targetBillId) async {
    await _rpc.call(
        'bill_merge', {'p_source': sourceBillId, 'p_target': targetBillId});
  }

  @override
  Future<String> splitToTakeaway(
      String billId, Map<String, int> lineQuantities) async {
    final result = await _rpc.call('bill_split_to_takeaway', {
      'p_bill': billId,
      'p_lines': [
        for (final entry in lineQuantities.entries)
          {'id': entry.key, 'qty': entry.value}
      ],
    });
    if (result is! String)
      throw FormatException('bill_split_to_takeaway cần trả mã bill');
    return result;
  }

  @override
  Future<void> attachCustomer(String billId, String phone, String name) async {
    await _rpc.call('bill_attach_customer',
        {'p_bill': billId, 'p_phone': phone, 'p_name': name});
  }

  @override
  Future<void> redeemPoints(String billId, int points) async {
    await _rpc
        .call('bill_redeem_points', {'p_bill': billId, 'p_points': points});
  }

  @override
  Future<void> applyVoucher(String billId, String code) async {
    await _rpc.call('bill_apply_voucher', {'p_bill': billId, 'p_code': code});
  }

  @override
  Future<void> issueVoucher(String phone, String code, int discount) async {
    await _rpc.call('customer_voucher_issue', {
      'p_phone': phone,
      'p_code': code,
      'p_discount': discount,
      'p_expires_at': DateTime.now()
          .add(const Duration(days: 30))
          .toUtc()
          .toIso8601String(),
    });
  }

  @override
  Future<List<PaidBill>> paidBills() => _parse(() async => [
        for (final r in asRows(await _rpc.call('paid_bills')))
          PaidBill.fromRow(r),
      ]);

  @override
  Future<String> cancelPaidBill(
          String billId, String ownerPin, String reason) =>
      _parse(() async {
        final result = await _rpc.call('cancel_paid_bill',
            {'p_bill': billId, 'p_owner_pin': ownerPin, 'p_reason': reason});
        if (result is! String) {
          throw FormatException(
              'cancel_paid_bill cần trả mã kết quả, nhận: $result');
        }
        return result;
      });

  Future<T> _parse<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on FormatException catch (e) {
      throw UnknownFailure(e);
    }
  }
}
