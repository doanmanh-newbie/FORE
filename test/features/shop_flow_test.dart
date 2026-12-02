import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fore/core/errors/app_failure.dart';
import 'package:fore/app/app_routes.dart';
import 'package:fore/features/shop/application/inbox_controller.dart';
import 'package:fore/features/shop/domain/shop_models.dart';
import 'package:fore/features/shop/domain/shop_repository.dart';
import 'package:fore/features/shop/presentation/invite_list.dart';

import '../support/fake_shop_repository.dart';

void main() {
  late FakeShopRepository repository;

  setUp(() => repository = FakeShopRepository());

  test('chủ tạo quán, tạo lỗi quyền được giữ lại cho UI xử lý', () async {
    await repository.createShop(shopName: 'Quán An', ownerName: 'An');
    expect(repository.createdShopName, 'Quán An');
    expect(repository.createdOwnerName, 'An');

    repository.failure = const OwnerOnlyFailure();
    await expectLater(
      repository.createShop(shopName: 'Quán khác', ownerName: 'An'),
      throwsA(isA<OwnerOnlyFailure>()),
    );
    expect(repository.createdShopName, 'Quán An');
  });

  test('chuyển quán chỉ cập nhật lựa chọn khi database chấp thuận', () async {
    await repository.selectShop('shop-2');
    expect(repository.selectedShopId, 'shop-2');

    repository.failure = const OwnerOnlyFailure();
    await expectLater(repository.selectShop('shop-forbidden'),
        throwsA(isA<OwnerOnlyFailure>()));
    expect(repository.selectedShopId, 'shop-2');
  });

  test('hộp thư nhận và từ chối lời mời, bỏ lời mời đã xử lý', () async {
    final first = _invite('invite-1');
    final second = _invite('invite-2');
    repository.invites = [first, second];
    final inbox = InboxController(repository);
    await inbox.load();

    expect(await inbox.accept(first), isNull);
    expect(repository.acceptedInviteIds, ['invite-1']);
    expect(inbox.invites.map((i) => i.id), ['invite-2']);

    expect(await inbox.decline(second), isNull);
    expect(repository.declinedInviteIds, ['invite-2']);
    expect(inbox.invites, isEmpty);
    inbox.dispose();
  });

  test('hộp thư đang mở tự tải lời mời mới theo chu kỳ', () async {
    final inbox = InboxController(repository);
    await inbox.load();
    expect(repository.myInvitesCalls, 1);

    inbox.startPolling(const Duration(milliseconds: 5));
    repository.invites = [_invite('new-invite')];
    await Future<void>.delayed(const Duration(milliseconds: 25));

    expect(repository.myInvitesCalls, greaterThan(1));
    expect(inbox.invites.map((invite) => invite.id), ['new-invite']);
    expect(inbox.newArrivals, 1);
    inbox.dispose();
  });

  testWidgets('route Hộp thư tự làm mới và hiện lời mời mới', (tester) async {
    await tester.pumpWidget(
      Provider<ShopRepository>.value(
        value: repository,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  AppRoutes.generate(
                    const RouteSettings(name: AppRoutes.inbox),
                  ),
                ),
                child: const Text('Mở Hộp thư'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở Hộp thư'));
    await tester.pumpAndSettle();
    expect(repository.myInvitesCalls, 1);

    repository.invites = [_invite('route-invite')];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(repository.myInvitesCalls, greaterThan(1));
    expect(find.text('Quán An'), findsOneWidget);
  });

  testWidgets('hộp thư cho thử lại khi tải lỗi và hiện lời mời sau đó',
      (tester) async {
    repository.failure = const OwnerOnlyFailure();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => InboxController(repository)..load(),
        child: const MaterialApp(
          home: Scaffold(body: InviteListView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);

    repository.failure = null;
    repository.invites = [_invite('retry-invite')];
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();

    expect(find.text('Quán An'), findsOneWidget);
    expect(find.text('Chấp nhận và vào quán'), findsOneWidget);
  });

  test('lỗi quyền khi xử lý lời mời được báo và không xóa lời mời', () async {
    final invite = _invite('invite-1');
    repository.invites = [invite];
    final inbox = InboxController(repository);
    await inbox.load();
    repository.failure = const OwnerOnlyFailure();

    final message = await inbox.accept(invite);
    expect(message, isNotNull);
    expect(inbox.invites, [invite]);
    inbox.dispose();
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('hộp thư vừa màn 360x800 ở cỡ chữ $scale', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      repository.invites = [
        Invite(
          id: 'long-invite',
          shopId: 'shop-1',
          shopName: 'Quán Trà Sữa Và Cà Phê Đặc Sản Nguyễn Huệ',
          invitedName: 'Nguyễn Thị Lan Anh',
          invitedByName: 'Trần Minh Tuấn',
          createdAt: DateTime.utc(2026, 10, 30),
        ),
      ];

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => InboxController(repository)..load(),
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const Scaffold(body: InviteListView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Chấp nhận và vào quán'), findsOneWidget);
    });

  }

}

Invite _invite(String id) => Invite(
      id: id,
      shopId: 'shop-1',
      shopName: 'Quán An',
      invitedName: 'Bình',
      invitedByName: 'An',
      createdAt: DateTime.utc(2026),
    );
