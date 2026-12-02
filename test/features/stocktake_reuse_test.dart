import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/stocktake/domain/stocktake_models.dart';
import 'package:fore/features/stocktake/presentation/stocktake_screen.dart';

import '../support/fakes.dart';

void main() {
  testWidgets(
      'kiểm kê: "Dùng lại tất cả" điền số lần trước, sửa 1 dòng rồi lưu đúng số',
      (tester) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = FakeStocktakeRepository()
      ..items = [
        CountItem(
            id: 'sua',
            name: 'Sữa đặc',
            unit: 'g',
            important: true,
            weekly: false,
            group: null,
            counted: false,
            lastQty: 1200,
            lastAt: DateTime(2026, 12, 1, 22)),
        CountItem(
            id: 'ly',
            name: 'Ly nhựa',
            unit: 'piece',
            important: false,
            weekly: false,
            group: null,
            counted: false,
            lastQty: 300,
            lastAt: DateTime(2026, 12, 1, 22)),
        const CountItem(
            id: 'moi',
            name: 'Nguyên liệu mới',
            unit: 'g',
            important: false,
            weekly: false,
            group: null,
            counted: false),
      ];

    await tester.pumpWidget(MaterialApp(
        home: StocktakeScreen(repository: repo, kind: CountKind.open)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Lần trước: 1200 g'), findsOneWidget);
    await tester.tap(find.text('Dùng lại tất cả số lần trước (2)'));
    await tester.pumpAndSettle();

    // Ly nhựa đã dùng bớt: sửa lại số này, các dòng khác giữ số lần trước.
    await tester.enterText(find.widgetWithText(TextField, '300'), '250');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu 2 dòng'));
    await tester.pumpAndSettle();

    expect(repo.saved, unorderedEquals(['sua=1200', 'ly=250']));
  });
}
