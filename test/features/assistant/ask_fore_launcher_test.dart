import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:fore/features/assistant/domain/assistant_repository.dart';
import 'package:fore/features/assistant/presentation/ask_fore_launcher.dart';
import 'package:fore/features/assistant/presentation/ask_fore_screen.dart';
import 'package:fore/features/auth/application/session_controller.dart';
import 'package:fore/features/auth/domain/auth_models.dart';

import '../../support/fake_assistant_repository.dart';
import '../../support/fake_auth_repository.dart';

Future<SessionController> _session(WidgetTester tester, StaffRole role) async {
  final auth = FakeAuthRepository()
    ..user = const AuthUser(id: 'u-1', email: 'qa@example.test')
    ..profile = Profile(
      staffId: 's-1',
      fullName: 'QA',
      role: role,
      hasPin: true,
      active: true,
      shopId: 'shop-1',
      shopName: 'Quán QA',
    );
  final session = SessionController(auth, minVisible: Duration.zero);
  await tester.runAsync(session.refreshAfterSignIn);
  return session;
}

Future<void> _pump(WidgetTester tester, SessionController session,
    ValueNotifier<String?> routeName) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<SessionController>.value(value: session),
      Provider<AssistantRepository>.value(value: FakeAssistantRepository()),
    ],
    child: MaterialApp(
      navigatorKey: navigatorKey,
      builder: (context, child) => AskForeLauncher(
        routeName: routeName,
        navigatorKey: navigatorKey,
        child: child!,
      ),
      home: const Scaffold(body: Text('Trang chủ')),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('phiên chủ → thấy nút Hỏi Fore; bấm → mở màn Hỏi Fore',
      (tester) async {
    final session = await _session(tester, StaffRole.owner);
    await _pump(tester, session, ValueNotifier<String?>('/'));
    expect(find.bySemanticsLabel('Hỏi Fore'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ask-fore-launcher')));
    await tester.pumpAndSettle();
    expect(find.byType(AskForeScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('phiên nhân viên → không thấy nút', (tester) async {
    final session = await _session(tester, StaffRole.staff);
    await _pump(tester, session, ValueNotifier<String?>('/'));
    expect(find.byKey(const ValueKey('ask-fore-launcher')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('route ops hoặc ask_fore → ẩn nút', (tester) async {
    final session = await _session(tester, StaffRole.owner);
    for (final name in ['ops', askForeRouteName]) {
      await _pump(tester, session, ValueNotifier<String?>(name));
      expect(find.byKey(const ValueKey('ask-fore-launcher')), findsNothing,
          reason: name);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
