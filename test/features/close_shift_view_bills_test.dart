import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/auth/application/session_controller.dart';
import 'package:fore/features/auth/domain/auth_models.dart';
import 'package:fore/features/home/home_screen.dart';
import 'package:provider/provider.dart';

import '../support/fake_auth_repository.dart';
import '../support/fakes.dart';

dynamic _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

void main() {
  testWidgets(
      'Đóng ca > Xem bill: chỉ còn đơn mang đi chưa thu thì mở tab Mang đi, không mở bản đồ bàn',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Mọi bàn đều trống; bill chặn đóng ca là đơn mang đi #2 chưa thu tiền.
    final tables = [
      for (final t in _fixture('table_map') as List)
        {...t as Map<String, dynamic>, 'bill_id': null, 'bill_no': null, 'portions': 0},
    ];
    final rpc = FakeRpcClient({
      'shop_info': _fixture('shop_info'),
      'current_shift': _fixture('current_shift'),
      'table_map': tables,
      'takeaway_orders': [(_fixture('takeaway_orders') as List).first],
      'shift_close_status': [
        {'open_bills': 1, 'missing_counts': 0}
      ],
    });
    final auth = FakeAuthRepository()
      ..user = const AuthUser(
          id: 'u1', email: 'an@quan.vn', accountKind: AccountKind.staff)
      ..profile = const Profile(
        staffId: 's1',
        fullName: 'Nguyễn An',
        role: StaffRole.staff,
        hasPin: false,
        active: true,
        shopId: 'shop-1',
        shopName: 'Quán A',
      );
    final session = SessionController(auth, minVisible: Duration.zero);
    await tester.runAsync(session.restore);

    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>.value(
        value: session,
        child: MaterialApp(home: OpsHomeScreen(rpc: rpc)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Đóng ca').first);
    await tester.pumpAndSettle();
    expect(find.text('Còn 1 bill đang mở'), findsOneWidget);

    await tester.tap(find.text('Xem bill'));
    await tester.pumpAndSettle();

    expect(find.text('Đơn chưa xong'), findsOneWidget);
    expect(find.text('Thu tiền'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('mở đơn rồi thoát mà chưa gọi món: app xin hủy bill trống trước khi tải lại',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final rpc = FakeRpcClient({
      'shop_info': _fixture('shop_info'),
      'current_shift': _fixture('current_shift'),
      'table_map': _fixture('table_map'),
      'takeaway_orders': _fixture('takeaway_orders'),
      'shift_close_status': _fixture('shift_close_status'),
      'bill_detail': _fixture('bill_detail'),
      'menu_for_sale': _fixture('menu_for_sale'),
      'discard_empty_bill': true,
    });
    final auth = FakeAuthRepository()
      ..user = const AuthUser(
          id: 'u1', email: 'an@quan.vn', accountKind: AccountKind.staff)
      ..profile = const Profile(
        staffId: 's1',
        fullName: 'Nguyễn An',
        role: StaffRole.staff,
        hasPin: false,
        active: true,
        shopId: 'shop-1',
        shopName: 'Quán A',
      );
    final session = SessionController(auth, minVisible: Duration.zero);
    await tester.runAsync(session.restore);

    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>.value(
        value: session,
        child: MaterialApp(home: OpsHomeScreen(rpc: rpc)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mang đi').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Bánh mì trứng').first);
    await tester.pumpAndSettle();
    final before = rpc.calls.where((c) => c.fn == 'takeaway_orders').length;

    await tester.binding.handlePopRoute(); // nút Back của máy/trình duyệt
    await tester.pumpAndSettle();

    final discard = rpc.calls.where((c) => c.fn == 'discard_empty_bill').toList();
    expect(discard, hasLength(1));
    expect(discard.single.params, {'p_bill': '5f5e4611-2fad-4373-bd87-203cb4bb99ea'});
    // Tải lại danh sách SAU khi hủy, để đơn trống không còn hiện.
    final idxDiscard = rpc.calls.indexWhere((c) => c.fn == 'discard_empty_bill');
    final idxReload = rpc.calls.lastIndexWhere((c) => c.fn == 'takeaway_orders');
    expect(idxReload, greaterThan(idxDiscard));
    expect(rpc.calls.where((c) => c.fn == 'takeaway_orders').length,
        greaterThan(before));

    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
