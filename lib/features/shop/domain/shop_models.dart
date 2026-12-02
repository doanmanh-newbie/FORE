/// Một quán mà tôi là thành viên (kết quả `my_shops()`).
class ShopMembership {
  const ShopMembership({
    required this.shopId,
    required this.shopName,
    required this.staffId,
    required this.isOwner,
    required this.displayName,
    required this.isCurrent,
  });

  factory ShopMembership.fromMap(Map<String, dynamic> m) => ShopMembership(
        shopId: m['shop_id'] as String,
        shopName: m['shop_name'] as String,
        staffId: m['staff_id'] as String,
        isOwner: m['role'] == 'owner',
        displayName: m['display_name'] as String,
        isCurrent: m['is_current'] as bool,
      );

  final String shopId;
  final String shopName;
  final String staffId;
  final bool isOwner;
  final String displayName;
  final bool isCurrent;
}

/// Lời mời vào quán trong hộp thư của tôi (kết quả `my_invites()`).
class Invite {
  const Invite({
    required this.id,
    required this.shopId,
    required this.shopName,
    required this.invitedName,
    required this.invitedByName,
    required this.createdAt,
  });

  factory Invite.fromMap(Map<String, dynamic> m) => Invite(
        id: m['invite_id'] as String,
        shopId: m['shop_id'] as String,
        shopName: m['shop_name'] as String,
        invitedName: m['invited_name'] as String,
        invitedByName: m['invited_by_name'] as String,
        createdAt: DateTime.parse(m['created_at'] as String).toLocal(),
      );

  final String id;
  final String shopId;
  final String shopName;

  /// Tên hiển thị chủ đặt cho mình trong quán.
  final String invitedName;
  final String invitedByName;
  final DateTime createdAt;
}
