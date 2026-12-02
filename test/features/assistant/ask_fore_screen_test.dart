import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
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

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AssistantRepository>.value(value: repo),
        Provider<KhoRepository>.value(value: _KhoForWaste()),
        ChangeNotifierProvider<OwnerTabRequests>.value(value: tabs),
      ],
      child: MaterialApp(
        navigatorObservers: [observer],
        home: const AskForeScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() {
    repo = FakeAssistantRepository();
    tabs = OwnerTabRequests();
    observer = _RecordingObserver();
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

  testWidgets('nguồn Đối soát → yêu cầu đổi sang tab 1', (tester) async {
    repo.reply = const AssistantReply(
      answer: 'Có 1 ca cần xử lý.',
      sources: [
        AssistantSource(code: AssistantSourceCode.doiSoat, label: 'Đối soát'),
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
    final button = tester
        .widget<IconButton>(find.byKey(const ValueKey('ask-fore-send')));
    expect(button.onPressed, isNull);
    gate.complete();
    await tester.pumpAndSettle();
  });
}
