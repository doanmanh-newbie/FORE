import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:fore/app/app_routes.dart';
import 'package:fore/features/auth/application/session_controller.dart';
import 'package:fore/features/auth/domain/auth_models.dart';
import 'package:fore/features/auth/presentation/splash_screen.dart';
import 'support/fake_auth_repository.dart';

void main() {
  testWidgets(
      'Splash mở lại khi phiên đã sẵn sàng (Back của trình duyệt về "/") thì đi tiếp, không kẹt',
      (tester) async {
    final auth = FakeAuthRepository()
      ..user = const AuthUser(id: 'owner-1', email: 'owner@example.test')
      ..profile = const Profile(
        staffId: 'owner-1',
        fullName: 'Chủ QA',
        role: StaffRole.owner,
        hasPin: false,
        active: true,
      );
    final session = SessionController(auth, minVisible: Duration.zero);
    await tester.runAsync(session.refreshAfterSignIn);
    expect(session.state, isA<SessionReady>());
    final contextCalls = auth.fetchSessionContextCalls;

    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>.value(
        value: session,
        child: MaterialApp(
          home: const SplashScreen(),
          routes: {
            AppRoutes.home: (_) => const Scaffold(body: Text('Trang chủ')),
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Trang chủ'), findsOneWidget);
    // Không tải lại phiên từ đầu.
    expect(auth.fetchSessionContextCalls, contextCalls);

    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
