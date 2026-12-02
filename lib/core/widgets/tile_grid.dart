import 'package:flutter/material.dart';

import '../design/colors.dart';
import '../design/typography.dart';

/// Một ô chọn nhanh: tên (tối đa 2 dòng) + dòng phụ, chạm để chọn.
class PickTileData {
  const PickTileData({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.strong = false,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool strong;
}

/// Lưới ô chọn cuộn được (dùng trong bảng chọn nguyên liệu…): nhiều mục trên một màn,
/// ô cao cố định theo cỡ chữ hệ thống nên vẫn dựng lười với danh sách dài.
class PickTileGrid extends StatelessWidget {
  const PickTileGrid({super.key, required this.items});

  final List<PickTileData> items;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.textScalerOf(context).scale(64);
    return GridView.builder(
      itemCount: items.length,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisExtent: height,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemBuilder: (context, i) {
        final it = items[i];
        return Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: AppColors.cardBorder),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: it.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(it.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                          fontWeight:
                              it.strong ? FontWeight.w700 : FontWeight.w600,
                          height: 1.2)),
                  Text(it.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lưới ô dạng thẻ: số cột tự tính theo bề rộng (tối thiểu [minColumns]),
/// các ô trong cùng một hàng cao bằng nhau. Dùng cho danh sách món, gọi món…
/// để thấy nhiều mục hơn mà không phải cuộn.
class TileGrid extends StatelessWidget {
  const TileGrid({
    super.key,
    required this.children,
    this.minTileWidth = 160,
    this.gap = 10,
    this.runGap,
    this.minColumns = 2,
    this.maxColumns = 6,
  });

  final List<Widget> children;
  final double minTileWidth;
  final double gap;

  /// Khoảng cách giữa các hàng; mặc định bằng [gap].
  final double? runGap;
  final int minColumns;
  final int maxColumns;

  /// Số cột cho bề rộng [width].
  static int columnsFor(double width,
          {double minTileWidth = 160, int minColumns = 2, int maxColumns = 6}) =>
      (width / minTileWidth).floor().clamp(minColumns, maxColumns);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final cols = columnsFor(constraints.maxWidth,
              minTileWidth: minTileWidth,
              minColumns: minColumns,
              maxColumns: maxColumns);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var start = 0; start < children.length; start += cols)
                Padding(
                  padding: EdgeInsets.only(bottom: runGap ?? gap),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < cols; i++) ...[
                          if (i > 0) SizedBox(width: gap),
                          Expanded(
                            child: start + i < children.length
                                ? children[start + i]
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
}
