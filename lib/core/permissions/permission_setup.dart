import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../firebase/firebase_services.dart';
import '../push/push_registration_controller.dart';
import 'app_permissions.dart';
import 'permission_primer.dart';

/// Cổng quyền của app: lấy từ Provider (test thay bằng [MemoryPermissionGateway]),
/// không có thì dùng quyền thật của máy.
PermissionGateway permissionGatewayOf(BuildContext context) =>
    context.read<PermissionGateway?>() ?? const DevicePermissionGateway();

/// Xin một quyền tại chỗ: màn giải thích của app trước, rồi hộp thoại hệ thống.
/// Thông báo đi qua Firebase Messaging để vừa xin quyền vừa đăng ký máy nhận push.
Future<PermissionAccess?> askPermission(
  BuildContext context,
  AppPermission permission, {
  int? step,
  int? total,
}) {
  final gateway = permissionGatewayOf(context);
  final push = context.read<PushRegistrationController?>();
  final firebase = context.read<FirebaseServices?>();
  Future<PermissionAccess> Function()? onAllow;
  if (permission == AppPermission.notification && push != null) {
    onAllow = () async {
      final enabled = await push.enable();
      if (!enabled) return gateway.request(permission);
      return gateway.status(permission);
    };
  }
  return showPermissionPrimer(
    context,
    permission: permission,
    gateway: gateway,
    onAllow: onAllow,
    step: step,
    total: total,
  ).then((result) {
    firebase?.logEvent('permission_prompt', {
      'permission': permission.name,
      'result': result?.name ?? 'later',
    });
    return result;
  });
}

/// Đảm bảo có quyền trước một thao tác (vd mở camera). Trả `true` nếu được dùng.
Future<bool> ensurePermission(
    BuildContext context, AppPermission permission) async {
  final result = await askPermission(context, permission);
  // Nền tảng không có khái niệm quyền này (web/desktop): để thao tác tự xử lý.
  return result == PermissionAccess.granted ||
      result == PermissionAccess.unsupported;
}
