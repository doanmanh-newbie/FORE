import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/widgets/fore_card.dart';
import '../../core/design/action_tile.dart';
import '../../core/widgets/fore_action_icons.dart';
import '../../core/widgets/page_scaffold.dart';
import '../inventory/presentation/ingredient_screens.dart';
import '../settings/domain/settings_models.dart';
import '../settings/presentation/audit_screen.dart';
import '../settings/presentation/firebase_screen.dart';
import '../settings/presentation/floor_screen.dart';
import '../settings/presentation/permissions_screen.dart';
import '../settings/presentation/shop_profile_screen.dart';

/// Tab "Thêm": ghi hao hụt, thu/chi tiền mặt, tài khoản và đăng xuất.
/// Các việc của chủ quán (báo cáo, thực đơn, cài đặt) sẽ thêm ở đây sau; nhân viên không thấy.
class MoreView extends StatelessWidget {
  const MoreView({
    super.key,
    required this.personName,
    this.header,
    required this.roleLabel,
    required this.shopName,
    required this.hasOpenShift,
    required this.isOwner,
    this.permissions,
    required this.onWaste,
    required this.onCash,
    this.onPaidBills,
    this.onSetPin,
    required this.onSwitchShop,
    required this.onInbox,
    required this.onTeam,
    required this.onSignOut,
  });

  final String personName;
  final Widget? header;
  final String roleLabel;
  final String shopName;

  /// Ghi hao hụt và thu/chi chỉ làm được khi đang có ca.
  final bool hasOpenShift;
  final bool isOwner;

  /// Quyền theo vai trò (nhân viên). Mỗi quyền chủ bật sẽ mở thêm một mục quản lý.
  final MyPermissions? permissions;
  final VoidCallback onWaste;
  final VoidCallback onCash;

  /// Bill đã thu trong ca (hủy bill thu nhầm bằng PIN chủ).
  final VoidCallback? onPaidBills;

  /// Chủ quán đặt mã PIN duyệt.
  final VoidCallback? onSetPin;
  final VoidCallback onSwitchShop;
  final VoidCallback onInbox;
  final VoidCallback onTeam;
  final VoidCallback onSignOut;

  bool _can(String key) => isOwner || (permissions?.can(key) ?? true);

  /// Các mục quản lý mở ra theo quyền chủ đã bật cho vai trò của nhân viên.
  List<Widget> _granted(BuildContext context) {
    final p = permissions;
    if (p == null) return const [];
    void open(Widget page) => Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => page));
    Widget tile(
            IconData icon, String title, String subtitle, VoidCallback onTap) =>
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ActionTile(
            icon: Icon(icon, color: AppColors.ink),
            title: title,
            subtitle: subtitle,
            onTap: onTap,
          ),
        );
    return [
      if (p.can('members.manage'))
        tile(Icons.groups_outlined, 'Nhân sự',
            'Xem, đổi vai trò, thu hồi thành viên', onTeam),
      if (p.can('inventory.costs'))
        tile(
            Icons.inventory_2_outlined,
            'Nguyên liệu và giá vốn',
            'Tồn, giá bình quân, lô hàng',
            () => open(const IngredientListScreen(readOnly: true))),
      if (p.can('floor.manage'))
        tile(
            Icons.table_restaurant_outlined,
            'Khu vực và bàn',
            'Thêm, sửa, tạm ẩn khu vực và bàn',
            () => open(const FloorScreen())),
      if (p.can('shop.manage'))
        tile(
            Icons.store_mall_directory_outlined,
            'Hồ sơ quán',
            'Tên, liên hệ, giờ mở cửa, hóa đơn',
            () => open(const ShopProfileScreen())),
      if (p.can('data.export'))
        tile(Icons.history_rounded, 'Nhật ký quản trị',
            'Ai đã thay đổi gì, xuất CSV', () => open(const AuditScreen())),
    ];
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
        header: header,
        children: [
          Text('Thêm', style: AppTextStyles.display),
          const SizedBox(height: 20),
          ActionTile(
            icon: Icon(Icons.storefront_outlined, color: AppColors.ink),
            title: shopName.isEmpty ? 'Quán' : shopName,
            subtitle: 'Đổi quán đang sử dụng',
            onTap: onSwitchShop,
          ),
          const SizedBox(height: 12),
          ActionTile(
            icon: Icon(ForeActionIcons.waste, color: AppColors.ink),
            title: 'Ghi hao hụt',
            subtitle: !_can('inventory.record')
                ? 'Vai trò của bạn chưa được bật quyền này'
                : hasOpenShift
                    ? 'Đổ bỏ, làm sai, cho nhân viên, thử vị'
                    : 'Mở ca để dùng',
            onTap: hasOpenShift && _can('inventory.record') ? onWaste : null,
          ),
          const SizedBox(height: 12),
          ActionTile(
            icon: Icon(ForeActionIcons.cashMovement, color: AppColors.ink),
            title: 'Thu / chi tiền mặt',
            subtitle:
                hasOpenShift ? 'Mua đá, chủ rút tiền...' : 'Mở ca để dùng',
            onTap: hasOpenShift ? onCash : null,
          ),
          if (onPaidBills != null) ...[
            const SizedBox(height: 12),
            ActionTile(
              icon: Icon(Icons.receipt_long_outlined, color: AppColors.ink),
              title: 'Bill đã thu',
              subtitle: hasOpenShift
                  ? 'Hủy bill thu nhầm (cần PIN chủ quán)'
                  : 'Mở ca để dùng',
              onTap: hasOpenShift ? onPaidBills : null,
            ),
          ],
          const SizedBox(height: 24),
          Text('Quản lý quán', style: AppTextStyles.sectionHeading),
          const SizedBox(height: 12),
          ActionTile(
            icon: Icon(Icons.mail_outline_rounded, color: AppColors.ink),
            title: 'Hộp thư',
            subtitle: 'Mã quán, lời mời',
            onTap: onInbox,
          ),
          if (!isOwner) ..._granted(context),
          if (isOwner) ...[
            const SizedBox(height: 12),
            ActionTile(
              icon: Icon(Icons.groups_outlined, color: AppColors.ink),
              title: 'Nhân viên',
              subtitle: 'Thêm và quản lý nhân viên',
              onTap: onTeam,
            ),
            if (onSetPin != null) ...[
              const SizedBox(height: 12),
              ActionTile(
                icon: Icon(Icons.pin_outlined, color: AppColors.ink),
                title: 'Mã PIN duyệt',
                subtitle: 'Duyệt hủy bill đã thu trên máy nhân viên',
                onTap: onSetPin,
              ),
            ],
          ],
          const SizedBox(height: 24),
          Text('Tài khoản', style: AppTextStyles.sectionHeading),
          const SizedBox(height: 12),
          ForeCard(
            radius: 20,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(personName, style: AppTextStyles.title),
                const SizedBox(height: 2),
                Text('$roleLabel · $shopName', style: AppTextStyles.caption),
                const SizedBox(height: 16),
                OutlinedButton(
                    onPressed: onSignOut, child: const Text('Đăng xuất')),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text('Ứng dụng', style: AppTextStyles.sectionHeading),
          const SizedBox(height: 12),
          ActionTile(
            icon: Icon(Icons.verified_user_outlined, color: AppColors.ink),
            title: 'Quyền truy cập',
            subtitle: 'Thông báo, camera, thư viện ảnh, vị trí',
            onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                    builder: (_) => const PermissionsScreen())),
          ),
          const SizedBox(height: 12),
          ActionTile(
            icon: Icon(Icons.local_fire_department_outlined,
                color: AppColors.ink),
            title: 'Kết nối Firebase',
            subtitle: 'Thông báo đẩy, Analytics, Crashlytics',
            onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                    builder: (_) => const FirebaseScreen())),
          ),
        ],
      );
}
