import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/assistant/domain/assistant_models.dart';
import 'package:fore/features/assistant/domain/assistant_repository.dart';
import 'package:fore/features/inventory/application/po_form_controller.dart';
import 'package:fore/features/inventory/domain/kho_models.dart';
import 'package:fore/features/inventory/domain/kho_repository.dart';
import 'package:fore/features/inventory/presentation/purchase_screens.dart';
import 'package:provider/provider.dart';

import '../../support/fake_assistant_repository.dart';
import '../../support/fake_kho_repository.dart';

class _PoKhoRepo extends FakeKhoRepository {
  @override
  Future<List<PickerItem>> picker() async => [
        PickerItem.fromJson(const {
          'id': 'i1',
          'name': 'Sữa tươi',
          'unit': 'ml',
          'stock': 100,
          'last_price': 28,
        }),
        PickerItem.fromJson(const {
          'id': 'i2',
          'name': 'Đường cát',
          'unit': 'g',
          'stock': 200,
        }),
      ];

  @override
  Future<List<SupplierOption>> supplierOptions() async => const [
        SupplierOption(id: 'sup1', name: 'Công ty Sữa'),
      ];
}

void main() {
  test('PoFormController.applyOcrResult điền khớp nguyên liệu, nhà cung cấp và ghi chú',
      () {
    final c = PoFormController(_PoKhoRepo(), isOwner: true);
    final summary = c.applyOcrResult(
      picker: [
        PickerItem.fromJson(const {'id': 'i1', 'name': 'Sữa tươi', 'unit': 'ml'}),
        PickerItem.fromJson(const {'id': 'i2', 'name': 'Đường cát', 'unit': 'g'}),
      ],
      suppliers: const [SupplierOption(id: 'sup1', name: 'Công ty Sữa')],
      ocr: const InvoiceOcrResult(
        supplierName: 'Công ty Sữa',
        note: 'HD-99',
        shippingFee: 15000,
        lines: [
          InvoiceOcrLine(
            rawName: 'Sữa tươi',
            ingredientId: 'i1',
            qty: 1000,
            unitPrice: 30,
          ),
          InvoiceOcrLine(
            rawName: 'Đường cát',
            qty: 500,
            unitPrice: 25,
          ),
          InvoiceOcrLine(
            rawName: 'Món lạ chưa có',
            qty: 10,
            unitPrice: 1000,
          ),
        ],
      ),
    );
    expect(summary.matched, 2);
    expect(summary.unmatched, ['Món lạ chưa có']);
    expect(c.supplierId, 'sup1');
    expect(c.shippingFee, 15000);
    expect(c.note, 'HD-99');
    expect(c.lines.length, 2);
    expect(c.lines.first.qty, 1000);
    expect(c.lines.first.unitPrice, 30);
  });

  testWidgets('PoFormScreen bấm Đọc ảnh hóa đơn (AI) → điền nháp lên màn hình',
      (tester) async {
    final assistant = FakeAssistantRepository()
      ..ocrResult = const InvoiceOcrResult(
        supplierName: 'Công ty Sữa',
        note: 'HD-102',
        shippingFee: 10000,
        lines: [
          InvoiceOcrLine(
            rawName: 'Sữa tươi',
            ingredientId: 'i1',
            qty: 2000,
            unitPrice: 29,
          ),
        ],
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KhoRepository>.value(value: _PoKhoRepo()),
          Provider<AssistantRepository>.value(value: assistant),
        ],
        child: MaterialApp(
          home: PoFormScreen(
            isOwner: true,
            pickInvoiceImage: () async => (
              bytes: Uint8List.fromList([1, 2, 3]),
              mimeType: 'image/jpeg',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('po-scan-invoice')));
    await tester.pumpAndSettle();

    expect(find.text('Sữa tươi'), findsOneWidget);
    expect(find.textContaining('Đã điền 1 nguyên liệu từ ảnh hóa đơn'),
        findsOneWidget);
  });

  test('OCR: hóa đơn có 2 dòng cùng nguyên liệu thì cộng dồn; tên nhà cung cấp rỗng không tự chọn',
      () {
    final c = PoFormController(_PoKhoRepo(), isOwner: true);
    c.applyOcrResult(
      picker: [
        PickerItem.fromJson(const {'id': 'i1', 'name': 'Sữa tươi', 'unit': 'ml'}),
      ],
      suppliers: const [SupplierOption(id: 'sup1', name: 'Công ty Sữa')],
      ocr: const InvoiceOcrResult(
        supplierName: ' ',
        lines: [
          InvoiceOcrLine(rawName: 'Sữa tươi', ingredientId: 'i1', qty: 1000, unitPrice: 30),
          InvoiceOcrLine(rawName: 'Sữa tươi', ingredientId: 'i1', qty: 1000, unitPrice: 20),
        ],
      ),
    );
    expect(c.lines, hasLength(1));
    expect(c.lines.single.qty, 2000);
    expect(c.lines.single.lineTotal, 50000, reason: '1000×30 + 1000×20');
    expect(c.supplierId, isNull);
  });
}
