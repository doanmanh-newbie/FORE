import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/design/colors.dart';
import '../../../core/design/spacing.dart';
import '../../../core/design/typography.dart';
import '../../../core/errors/failure_messages.dart';
import '../../../core/format.dart';
import '../../shift/operations/application/ops_shift_controller.dart';
import '../../stocktake/domain/stocktake_models.dart';
import '../application/async_data.dart';
import '../application/kho_format.dart';
import '../domain/kho_models.dart';
import '../domain/kho_repository.dart';
import 'kho_widgets.dart';
import 'purchase_screens.dart';
import 'waste_screens.dart';
import '../../../core/widgets/lazy_list_view.dart';
import '../../../core/widgets/tile_grid.dart';

/// Tab Kho của nhân viên trong ca: việc cần làm, KHÔNG có số tồn hay giá (đếm mù).
/// Giữ nguyên hai lối đếm mở ca / đóng ca của luồng đối soát.
class StaffKhoHome extends StatefulWidget {
  const StaffKhoHome({
    super.key,
    required this.shift,
    required this.onCount,
    this.canRecord = true,
  });

  final OpsShiftController shift;
  final void Function(CountKind kind) onCount;

  /// Quyền "Ghi nhận kho" (chủ có thể tắt cho từng vai trò). Tắt thì ẩn nhập hàng / hao hụt.
  final bool canRecord;

  @override
  State<StaffKhoHome> createState() => _StaffKhoHomeState();
}

class _StaffKhoHomeState extends State<StaffKhoHome> {
  late final KhoRepository _repo = context.read<KhoRepository>();
  late final AsyncData<StaffInventoryHomeData> _data =
      AsyncData(_repo.staffHome)..load();

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _data.load(silent: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _data,
        builder: (context, _) {
          final d = _data.data;
          return RefreshIndicator(
            onRefresh: () => _data.load(silent: true),
            child: LazyListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                  AppSizes.pagePadding,
                  AppSizes.pageTopPadding,
                  AppSizes.pagePadding,
                  AppSizes.pageBottomPadding),
              children: [
                Text('Kho trong ca', style: AppTextStyles.pageTitle),
                const SizedBox(height: 2),
                Text(
                  d == null
                      ? 'Việc kho của bạn hôm nay'
                      : '${shiftLabel(d.shiftOpenedAt)}${d.shiftOpenedAt == null ? '' : ' · từ ${formatHm(d.shiftOpenedAt!)}'}'
                          ' · ${d.staffName}',
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 16),
                if (d == null && _data.failure != null)
                  KhoNote(_data.failure!.userMessage,
                      icon: Icons.cloud_off_outlined),
                if (d?.hint != null) ...[
                  KhoNote(
                    'Dùng lô ${d!.hint!.lotCode} (${d.hint!.ingredientName}) trước'
                    '${d.hint!.expiry == null ? '' : ' · HSD ${formatShortDate(d.hint!.expiry!)}'}',
                    icon: Icons.event_available_outlined,
                  ),
                  const SizedBox(height: 12),
                ],
                if (!widget.canRecord)
                  const KhoNote(
                      'Vai trò của bạn chưa được bật "Ghi nhận kho". Nhờ chủ quán bật trong Vai trò và phân quyền.',
                      icon: Icons.lock_outline_rounded)
                else
                  TileGrid(children: [
                    _ActionTile(
                      icon: Icons.local_shipping_outlined,
                      title: 'Nhập hàng nhanh',
                      subtitle: 'Ghi đúng lượng nhận. Giá do chủ bổ sung sau',
                      onTap: () => _go(const PoFormScreen(isOwner: false)),
                    ),
                    _ActionTile(
                      icon: Icons.delete_outline_rounded,
                      title: 'Ghi hao hụt',
                      subtitle: 'Hết hạn, đổ vỡ, căn chỉnh máy…',
                      onTap: () => _go(const WasteEntryScreen()),
                    ),
                  ]),
                const KhoSectionTitle('Đếm kho theo ca'),
                TileGrid(children: [
                  _ActionTile(
                    icon: Icons.wb_sunny_outlined,
                    title: 'Đếm kho đầu ca',
                    subtitle: 'Làm khi vừa mở ca',
                    onTap: () => widget.onCount(CountKind.open),
                  ),
                  _ActionTile(
                    icon: Icons.nightlight_outlined,
                    title: 'Đếm kho cuối ca',
                    subtitle: 'Làm trước khi đóng ca',
                    onTap: () => widget.onCount(CountKind.close),
                  ),
                ]),
              ],
            ),
          );
        },
      );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  // Ô dọc trong lưới 2 cột: biểu tượng, tên việc, mô tả ngắn.
  Widget build(BuildContext context) => KhoCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.navIndicator,
                borderRadius: BorderRadius.circular(AppSizes.radiusTile),
              ),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, color: AppColors.brand),
              ),
            ),
            const SizedBox(height: 10),
            Text(title, style: AppTextStyles.cardTitle),
            const SizedBox(height: 2),
            Text(subtitle,
                style: AppTextStyles.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      );
}
