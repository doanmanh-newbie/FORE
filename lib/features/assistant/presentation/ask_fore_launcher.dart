import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/app.dart' show appNavigatorKey;
import '../../../core/theme/app_colors.dart';
import '../../auth/application/session_controller.dart';
import '../../auth/domain/auth_models.dart';
import 'ask_fore_screen.dart';

/// Route chế độ bán hàng của chủ (OpsHomeScreen): nút nổi ẩn ở đây.
const opsRouteName = 'ops';

/// Theo dõi tên route trang (PageRoute) đang ở trên cùng để nút nổi biết khi nào ẩn.
class AssistantRouteObserver extends NavigatorObserver {
  final current = ValueNotifier<String?>(null);

  void _set(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    final name = route.settings.name;
    // Navigator đang dựng/khóa: cập nhật sau để không gọi rebuild giữa lúc build.
    scheduleMicrotask(() => current.value = name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _set(previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && route.isCurrent) _set(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null && newRoute.isCurrent) _set(newRoute);
  }
}

/// Nút nổi "Hỏi Fore" ở mọi màn của chủ quán. Gắn một lần trong `MaterialApp.builder`
/// (nằm trên Navigator nên push qua [navigatorKey]). Chỉ là lối vào: server vẫn chặn người không phải chủ.
class AskForeLauncher extends StatelessWidget {
  const AskForeLauncher({
    super.key,
    required this.child,
    required this.routeName,
    this.navigatorKey,
  });

  final Widget child;
  final ValueListenable<String?> routeName;

  /// Mặc định [appNavigatorKey]; test truyền key riêng.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SessionController>().state;
    final isOwner =
        state is SessionReady && state.profile.role == StaffRole.owner;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bottom = MediaQuery.paddingOf(context).bottom + 96;
    return Stack(children: [
      child,
      if (isOwner && !keyboardOpen)
        ValueListenableBuilder<String?>(
          valueListenable: routeName,
          builder: (context, name, _) {
            if (name == askForeRouteName || name == opsRouteName) {
              return const SizedBox.shrink();
            }
            return Positioned(
              right: 16,
              bottom: bottom,
              child: _LauncherButton(
                onPressed: () => (navigatorKey ?? appNavigatorKey)
                    .currentState
                    ?.push(AskForeScreen.route()),
              ),
            );
          },
        ),
    ]);
  }
}

class _LauncherButton extends StatelessWidget {
  const _LauncherButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Hỏi Fore',
        excludeSemantics: true,
        child: Material(
          key: const ValueKey('ask-fore-launcher'),
          color: AppColors.brand,
          shape: const CircleBorder(),
          elevation: 4,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(Icons.auto_awesome_rounded, color: AppColors.onInk),
            ),
          ),
        ),
      );
}
