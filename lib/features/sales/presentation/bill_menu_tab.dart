part of 'bill_screen.dart';

class _BillLoadingState extends StatelessWidget {
  const _BillLoadingState();

  @override
  Widget build(BuildContext context) => const LazyListView(
        padding: EdgeInsets.all(16),
        children: [
          SkeletonBox(height: 44),
          SizedBox(height: 18),
          SkeletonBox(height: 20, width: 130),
          SizedBox(height: 10),
          SkeletonBox(height: 112),
          SizedBox(height: 12),
          SkeletonBox(height: 112),
          SizedBox(height: 12),
          SkeletonBox(height: 112),
        ],
      );
}

/// Header của bill (bộ Navy): nền sáng, nút quay lại tròn, tiêu đề mực đậm.
class _BillHeader extends StatelessWidget {
  const _BillHeader({
    required this.title,
    required this.subtitle,
    required this.onBack,
    required this.onCancel,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: AppColors.background,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                _RoundButton(
                  child: IconButton(
                    tooltip: 'Quay lại',
                    color: AppColors.textPrimary,
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                            fontFamily: AppFonts.body,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      if (subtitle.isNotEmpty)
                        Text(subtitle,
                            style: TextStyle(
                              fontFamily: AppFonts.body,
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                if (onCancel != null)
                  PopupMenuButton<String>(
                    tooltip: 'Thêm',
                    icon: Icon(Icons.more_horiz_rounded,
                        color: AppColors.textPrimary),
                    onSelected: (_) => onCancel!(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'cancel', child: Text('Hủy bill')),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
}

/// Nút tròn nền trắng viền mảnh, cùng kiểu đầu trang chung.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.surface,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Center(child: child),
      );
}

/// "Gọi món" / "Bill (n)": công tắc viên thuốc như các màn khác.
class _Segmented extends StatelessWidget {
  const _Segmented(
      {required this.labels, required this.selected, required this.onChanged});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => PillSegmented<int>(
        value: selected,
        items: [for (var i = 0; i < labels.length; i++) (i, labels[i])],
        onChanged: onChanged,
      );
}

// ---------------------------------------------------------------- tab "Gọi món"
class _MenuTab extends StatelessWidget {
  const _MenuTab({super.key, required this.controller});

  final BillController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (!c.isOpen) {
      return const EmptyState(
        icon: ForeIcons.lock,
        title: 'Bill đã đóng',
        message: 'Không gọi thêm món được nữa. Xem các dòng ở tab Bill.',
      );
    }
    final items = c.visibleMenu;
    return LayoutBuilder(builder: (context, constraints) {
      // Lưới ô: càng rộng càng nhiều cột, tối thiểu 2 cột trên điện thoại.
      const gap = 10.0;
      // Chia hàng ngay trong danh sách để vẫn dựng lười với thực đơn dài.
      final cols = TileGrid.columnsFor(constraints.maxWidth - 32);
      final rows = <List<MenuItemEntry>>[
        for (var i = 0; i < items.length; i += cols)
          items.sublist(i, (i + cols).clamp(0, items.length)),
      ];
      return LazyListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          TextField(
            onChanged: c.setQuery,
            decoration: InputDecoration(
              hintText: 'Tìm món',
              isDense: true,
              prefixIcon:
                  Icon(Icons.search_rounded, color: AppColors.textSecondary),
            ),
          ),
          if (c.groups.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: LazyListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _GroupChip(
                      label: 'Tất cả',
                      selected: c.selectedGroup == null,
                      onTap: () => c.selectGroup(null)),
                  for (final g in c.groups)
                    _GroupChip(
                        label: g,
                        selected: c.selectedGroup == g,
                        onTap: () => c.selectGroup(g)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (c.menu.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                'Thực đơn đang trống. Chủ quán cần thêm món trước.',
                textAlign: TextAlign.center,
                style: AppTextStyles.body,
              ),
            )
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text('Không có món nào khớp.',
                  textAlign: TextAlign.center, style: AppTextStyles.body),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < cols; i++) ...[
                        if (i > 0) const SizedBox(width: gap),
                        Expanded(
                          child: i < row.length
                              ? _MenuItemTile(item: row[i], controller: c)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
      );
    });
  }
}

class _GroupChip extends StatelessWidget {
  const _GroupChip(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: PressableScale(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.of(context, const Duration(milliseconds: 180)),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // Nhóm đang chọn: viên mù tạt chữ rêu.
            decoration: BoxDecoration(
              color: selected ? AppColors.accent : AppColors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                  color: selected ? AppColors.accent : AppColors.border),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppFontSizes.s14,
                fontWeight: FontWeight.w600,
                color: selected ? AppColors.onAccent : AppColors.ink,
              ),
            ),
          ),
        ),
      );
}

/// Ô món gọn dạng lưới: chạm vào size để thêm 1, nút "−" để bớt.
class _MenuItemTile extends StatelessWidget {
  const _MenuItemTile({required this.item, required this.controller});

  final MenuItemEntry item;
  final BillController controller;

  @override
  Widget build(BuildContext context) {
    final total =
        item.sizes.fold<int>(0, (n, s) => n + controller.cartQty(s.id));
    return AnimatedContainer(
      duration: Motion.of(context, const Duration(milliseconds: 160)),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: total > 0 ? AppColors.brand : AppColors.cardBorder,
          width: total > 0 ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(item.name,
              style: AppTextStyles.bodyStrong,
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
          const Spacer(),
          for (final size in item.sizes)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _SizeAddButton(
                label: item.sizes.length > 1 || size.name.isNotEmpty
                    ? size.name
                    : '',
                price: size.price,
                qty: controller.cartQty(size.id),
                max: controller.maxLineQty,
                onChanged: (q) => controller.setCartQty(size.id, q),
              ),
            ),
        ],
      ),
    );
  }
}

/// Một size trong ô món: chạm cả nút để +1; khi đã chọn hiện "×n" và nút "−".
class _SizeAddButton extends StatelessWidget {
  const _SizeAddButton({
    required this.label,
    required this.price,
    required this.qty,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int price;
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = qty > 0;
    final fg = active ? AppColors.white : AppColors.brand;
    final radius = BorderRadius.circular(10);
    return Row(
      children: [
        if (active) ...[
          Semantics(
            label: 'Giảm',
            button: true,
            excludeSemantics: true,
            child: Material(
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: AppColors.border),
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: () => onChanged(qty - 1),
                child: SizedBox(
                  width: 36,
                  height: 40,
                  child: Icon(Icons.remove_rounded,
                      size: 18, color: AppColors.ink),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
        Expanded(
          child: Semantics(
            label: 'Tăng',
            hint: '${label.isEmpty ? '' : '$label · '}${formatVnd(price)}',
            value: active ? '$qty' : null,
            button: true,
            excludeSemantics: true,
            child: Material(
              color: active ? AppColors.brand : AppColors.tint,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: qty >= max ? null : () => onChanged(qty + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        // Đã chọn: nút hẹp hơn (có "−"), chỉ cần size và số lượng.
                        Expanded(
                          child: Text(
                            active
                                ? label
                                : [if (label.isNotEmpty) label, formatVnd(price)]
                                    .join('  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: AppFontSizes.s14,
                                fontWeight: FontWeight.w700,
                                color: fg),
                          ),
                        ),
                        Text(active ? '×$qty' : '+',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: AppFontSizes.s16,
                                color: fg)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- tab "Bill"
