import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:fore/core/design/app_theme.dart';
import 'package:fore/features/assistant/data/assistant_history_store.dart';
import 'package:fore/features/assistant/domain/assistant_models.dart';
import 'package:fore/features/assistant/domain/assistant_repository.dart';
import 'package:fore/features/assistant/presentation/ask_fore_screen.dart';
import 'package:fore/features/inventory/domain/kho_models.dart';
import 'package:fore/features/inventory/domain/kho_repository.dart';
import 'package:fore/features/owner/application/owner_tab_requests.dart';

import '../../support/fake_assistant_repository.dart';
import '../../support/fake_kho_repository.dart';

/// Màn Hao hụt được mở thật với tổng quan rỗng.
class _KhoForWaste extends FakeKhoRepository {
  @override
  Future<WasteOverview> wasteOverview(DateTime from, DateTime to) async =>
      WasteOverview.fromJson(const {});
}

class _RecordingObserver extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushed.add(route);
}

void main() {
  late FakeAssistantRepository repo;
  late OwnerTabRequests tabs;
  late _RecordingObserver observer;
  late AssistantHistoryStore historyStore;

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AssistantRepository>.value(value: repo),
        Provider<KhoRepository>.value(value: _KhoForWaste()),
        ChangeNotifierProvider<OwnerTabRequests>.value(value: tabs),
      ],
      child: MaterialApp(
        // theme thật: nút Filled/Outlined mặc định rộng vô hạn, phải không vỡ trong Row
        theme: AppTheme.light(),
        navigatorObservers: [observer],
        home: AskForeScreen(historyStore: historyStore),
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repo = FakeAssistantRepository();
    tabs = OwnerTabRequests();
    observer = _RecordingObserver();
    historyStore = AssistantHistoryStore.memory();
  });

  testWidgets('bấm gợi ý → câu trả lời, số liệu, nguồn và nút Mở',
      (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Hôm nay hao hụt bao nhiêu?'));
    await tester.pumpAndSettle();

    expect(find.text(repo.reply.answer), findsOneWidget);
    expect(find.text('412.000đ'), findsOneWidget);
    expect(find.text('Nguồn: Kho → Hao hụt'), findsOneWidget);
    expect(find.text('Mở'), findsOneWidget);

    final before = observer.pushed.length;
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(observer.pushed.length, before + 1);
  });

  testWidgets('nguồn Đối soát → yêu cầu đổi sang tab 1 và giữ target',
      (tester) async {
    repo.reply = const AssistantReply(
      answer: 'Có 1 ca cần xử lý.',
      sources: [
        AssistantSource(
          code: AssistantSourceCode.doiSoat,
          label: 'Đối soát',
          target: 'shift-42',
        ),
      ],
      facts: [],
      verified: true,
    );
    await pumpScreen(tester);
    await tester.tap(find.text('Ca nào cần xử lý?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(tabs.pending, 1);
    expect(tabs.target, 'shift-42');
  });

  testWidgets('hướng dẫn từng bước → nút Mở ngay tại bước, không lặp ở cuối',
      (tester) async {
    repo.reply = const AssistantReply(
      answer: 'Cách dùng đối soát:\n'
          'Bước 1: Mở tab Đối soát, chọn Cần chú ý. [[doi_soat]]\n'
          'Bước 2: Hỏi lại ca trực.',
      sources: [
        AssistantSource(
          code: AssistantSourceCode.doiSoat,
          label: 'Đối soát',
          target: 'shift-42',
        ),
      ],
      facts: [],
      verified: true,
    );
    await pumpScreen(tester);
    await tester.tap(find.text('Ca nào cần xử lý?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('[['), findsNothing);
    expect(find.text('Nguồn: Đối soát'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ask-fore-step-open-doi_soat')));
    await tester.pumpAndSettle();
    expect(tabs.pending, 1);
    expect(tabs.target, 'shift-42');
  });

  testWidgets('lỗi AI_BUSY → câu tiếng Việt', (tester) async {
    repo.failure = AssistantFailure.fromCode('AI_BUSY');
    await pumpScreen(tester);
    await tester.tap(find.text('Hôm nay lãi bao nhiêu?'));
    await tester.pumpAndSettle();
    expect(find.text('Trợ lý đang bận, thử lại sau ít phút.'), findsOneWidget);
  });

  testWidgets('đang gửi → nút gửi tắt', (tester) async {
    final gate = Completer<void>();
    repo.gate = gate;
    await pumpScreen(tester);
    await tester.enterText(find.byType(TextField), 'hôm nay bán bao nhiêu?');
    await tester.tap(find.byKey(const ValueKey('ask-fore-send')));
    await tester.pump();
    final button =
        tester.widget<IconButton>(find.byKey(const ValueKey('ask-fore-send')));
    expect(button.onPressed, isNull);
    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('hasAccess=false → hiện thẻ khóa VIP, không có ô gửi',
      (tester) async {
    repo.access = false;
    await pumpScreen(tester);
    expect(find.text('Hỏi Fore là tính năng VIP'), findsOneWidget);
    expect(find.text('Nạp VIP 50.000đ để sử dụng'), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-fore-send')), findsNothing);
    expect(find.byKey(const ValueKey('ask-fore-review')), findsNothing);
  });

  testWidgets('hasAccess=true → nút Rà soát hôm nay gửi reviewQuestion',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('Hôm nay tôi cần kiểm tra gì?'), findsOneWidget);
    expect(find.text('Tóm tắt quán hôm nay'), findsOneWidget);
    expect(find.text('Fore giúp mình được gì?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ask-fore-review')));
    await tester.pumpAndSettle();
    expect(repo.lastHistory.single.text, reviewQuestion);
    expect(find.text(repo.reply.answer), findsOneWidget);
  });

  testWidgets('ask ném VIP_REQUIRED → chuyển sang thẻ khóa VIP',
      (tester) async {
    repo.failure = AssistantFailure.fromCode('VIP_REQUIRED');
    await pumpScreen(tester);
    await tester.tap(find.byKey(const ValueKey('ask-fore-review')));
    await tester.pumpAndSettle();
    expect(find.text('Hỏi Fore là tính năng VIP'), findsOneWidget);
    expect(find.text('Nạp VIP 50.000đ để sử dụng'), findsOneWidget);
    expect(find.byKey(const ValueKey('ask-fore-send')), findsNothing);
  });

  testWidgets('mỗi lần vào là đoạn chat mới, xem danh sách và mở lại đoạn cũ',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('Tôi sử dụng app như thế nào?'), findsOneWidget);
    expect(find.text('Không có thời gian mò từng chức năng'), findsOneWidget);
    expect(find.text('Hiện tại tôi có mấy quán?'), findsOneWidget);

    await tester.tap(find.text('Tôi sử dụng app như thế nào?'));
    await tester.pumpAndSettle();
    expect(find.text(repo.reply.answer), findsOneWidget);

    // Bấm nút Đoạn chat mới → trở về đoạn mới trống.
    await tester.tap(find.byKey(const ValueKey('ask-fore-new-chat')));
    await tester.pumpAndSettle();
    expect(find.text(repo.reply.answer), findsNothing);

    // Tạo lại màn hình với cùng store → vào đoạn chat mới trống, đoạn cũ nằm trong danh sách.
    await pumpScreen(tester);
    expect(find.text(repo.reply.answer), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ask-fore-history')));
    await tester.pumpAndSettle();
    expect(find.text('Danh sách đoạn chat'), findsOneWidget);
    expect(find.text('Tôi sử dụng app như thế nào?'), findsNWidgets(2));

    // Mở lại đoạn chat cũ từ danh sách.
    await tester.tap(find.text('Tôi sử dụng app như thế nào?').last);
    await tester.pumpAndSettle();
    expect(find.text(repo.reply.answer), findsOneWidget);

    // Xóa tất cả lịch sử từ danh sách.
    await tester.tap(find.byKey(const ValueKey('ask-fore-history')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ask-fore-clear-all')));
    await tester.pumpAndSettle();
    expect(find.text(repo.reply.answer), findsNothing);
  });

  testWidgets('sao chép câu trả lời và dán vào ô nhập', (tester) async {
    String? clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': clipboardText ?? ''};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpScreen(tester);
    await tester.tap(find.byKey(const ValueKey('ask-fore-review')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ask-fore-copy')));
    await tester.pumpAndSettle();
    expect(clipboardText, repo.reply.answer);

    await tester.tap(find.byKey(const ValueKey('ask-fore-paste')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, repo.reply.answer);
  });

  testWidgets('chủ gửi yêu cầu mở VIP và kiểm tra lại để mở khóa',
      (tester) async {
    repo.access = false;
    await pumpScreen(tester);
    await tester.enterText(
        find.byKey(const ValueKey('ask-fore-vip-note')), 'Đã nạp 50k');
    await tester.tap(find.byKey(const ValueKey('ask-fore-request-vip')));
    await tester.pumpAndSettle();

    expect(repo.lastRequestNote, 'Đã nạp 50k');
    expect(find.text('Đã gửi yêu cầu mở VIP — đang chờ admin duyệt.'),
        findsOneWidget);

    repo.access = true;
    await tester.tap(find.byKey(const ValueKey('ask-fore-refresh-vip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ask-fore-send')), findsOneWidget);
  });

  testWidgets('admin bấm Duyệt tất cả để mở VIP cho mọi yêu cầu đang chờ',
      (tester) async {
    repo
      ..access = true
      ..isAdmin = true
      ..pendingCount = 2
      ..vipRequests = [
        const VipRequestEntry(
            email: 'sv1@lop.vn', shopName: 'A', requesterName: '', note: ''),
        const VipRequestEntry(
            email: 'sv2@lop.vn', shopName: 'B', requesterName: '', note: ''),
      ];
    await pumpScreen(tester);
    await tester.tap(find.byKey(const ValueKey('ask-fore-vip-admin')));
    await tester.pumpAndSettle();
    expect(find.text('Duyệt tất cả (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('vip-approve-all')));
    await tester.pumpAndSettle();
    expect(repo.vipEmails.map((v) => v.email),
        containsAll(['sv1@lop.vn', 'sv2@lop.vn']));
    expect(find.text('Đã duyệt'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('vip-approve-all')), findsNothing);
  });

  testWidgets('admin thấy nút Duyệt VIP và chấp nhận yêu cầu ngay trên app',
      (tester) async {
    repo
      ..access = true
      ..isAdmin = true
      ..pendingCount = 1
      ..vipRequests = [
        const VipRequestEntry(
          email: 'ban@lop.vn',
          shopName: 'Quán Trà',
          requesterName: 'Minh',
          note: 'Thầy test',
        ),
      ];
    await pumpScreen(tester);
    expect(find.text('Duyệt VIP (1)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ask-fore-vip-admin')));
    await tester.pumpAndSettle();
    expect(find.text('ban@lop.vn'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('vip-approve-ban@lop.vn')));
    await tester.pumpAndSettle();
    expect(repo.lastDecidedEmail, 'ban@lop.vn');
    expect(repo.lastDecidedApprove, isTrue);
    expect(find.text('Đã duyệt'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('ask-fore-admin-limit')), '300');
    await tester.tap(find.byKey(const ValueKey('ask-fore-admin-save-limit')));
    await tester.pumpAndSettle();
    expect(repo.dailyLimit, 300);

    await tester.tap(find.byKey(const ValueKey('ask-fore-send-brief')));
    await tester.pumpAndSettle();
    expect(repo.dailyBriefCalls, 1);
  });
}
