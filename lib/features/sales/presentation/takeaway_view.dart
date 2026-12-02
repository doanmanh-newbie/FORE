import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/application/load_phase.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/failure_messages.dart';
import '../../../core/format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/fore_button.dart';
import '../../../core/widgets/fore_card.dart';
import '../../../core/widgets/ops_icon.dart';
import '../../../core/widgets/notify.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/tile_grid.dart';
import '../application/takeaway_controller.dart';
import '../domain/sales_models.dart';

/// Tab "Mang đi" (thiết kế "Home / Take-away"): đơn chưa xong, cũ nhất ở trên.
/// Đơn đã thu tiền có nút "Xong" (bấm xong thì đơn biến mất); đơn chưa thu có nút "Thu tiền".
class TakeawayView extends StatelessWidget {
  const TakeawayView({
    super.key,
    required this.takeaway,
    required this.servingLabel,
    required this.onOpenBill,
  });

  final TakeawayController takeaway;
  final String servingLabel;
  final Future<void> Function(String billId) onOpenBill;

  Future<void> _create(BuildContext context) async {
    final id = await guarded(context, takeaway.createOrder);
    if (id != null && context.mounted) await onOpenBill(id);
  }

  @override
  Widget build(BuildContext viewContext) => ListenableBuilder(
        listenable: takeaway,
        builder: (context, _) {
          final c = takeaway;
          if (c.phase == LoadPhase.loading && c.orders.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (c.phase == LoadPhase.error) {
            final failure = c.failure;
            final diagnostic = failure is DatabaseFailure
                ? '\n\nMã lỗi: ${failure.code}'
                : kDebugMode && failure is UnknownFailure
                    ? '\n\nChi tiết kỹ thuật: ${failure.detail}'
                    : '';
            return ErrorRetry(
              message:
                  '${failure?.userMessage ?? 'Không tải được danh sách đơn.'}$diagnostic',
              onRetry: c.load,
            );
          }
          return LayoutBuilder(builder: (context, constraints) {
          // Lưới ô: 2 đơn cạnh nhau trên điện thoại, nhiều hơn trên máy tính bảng.
          final cols = TileGrid.columnsFor(constraints.maxWidth - 32);
          final rowCount = (c.orders.length + cols - 1) ~/ cols;
          return RefreshIndicator(
            onRefresh: c.load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              itemCount: c.orders.isEmpty ? 2 : rowCount + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Đơn chưa xong',
                                  style: AppTextStyles.sectionHeading),
                              const SizedBox(height: 2),
                              Text('Cũ nhất ở trên',
                                  style: AppTextStyles.caption),
                            ],
                          ),
                        ),
                        ForeButton(
                          label: 'Tạo đơn',
                          icon: Icons.add_rounded,
                          expand: false,
                          height: 48,
                          // Dùng context của cả màn, KHÔNG phải của nút: khi danh sách đang rỗng, tải lại
                          // sau khi tạo đơn thay nó bằng vòng xoay và gỡ nút khỏi cây giao diện,
                          // nên context của nút hết hiệu lực trước khi kịp mở màn gọi món.
                          onPressed: c.busy ? null : () => _create(viewContext),
                        ),
                      ],
                    ),
                  );
                }
                if (c.orders.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.only(top: 48),
                    child: EmptyState(
                      icon: ForeIcons.bag,
                      title: 'Không có đơn nào đang chờ',
                      message:
                          'Đơn mang đi mới sẽ hiện ở đây cho tới khi bấm "Xong".',
                    ),
                  );
                }
                final start = (index - 1) * cols;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < cols; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(
                            child: start + i < c.orders.length
                                ? _OrderCard(
                                    order: c.orders[start + i],
                                    servingLabel: servingLabel,
                                    longest:
                                        c.isLongestWaiting(c.orders[start + i]),
                                    busy: c.busy,
                                    onOpen: () => onOpenBill(
                                        c.orders[start + i].billId),
                                    onDone: () => guarded(context,
                                        () => c.markDone(c.orders[start + i])),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          );
          });
        },
      );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.servingLabel,
    required this.longest,
    required this.busy,
    required this.onOpen,
    required this.onDone,
  });

  final TakeawayOrder order;
  final String servingLabel;
  final bool longest;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final waited = DateTime.now().difference(order.openedAt);
    return Semantics(
      button: true,
      label: 'Mở đơn mang đi ${formatBillNo(order.billNo)}',
      // Ô gọn trong lưới: giờ + số bill, món (tối đa 3 dòng), trạng thái, nút ở đáy.
      child: ForeCard(
        onTap: onOpen,
        radius: 18,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  formatClock(order.openedAt),
                  style: TextStyle(
                      fontSize: AppFontSizes.s18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(formatBillNo(order.billNo),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.captionStrong),
                ),
              ],
            ),
            if (longest) ...[
              const SizedBox(height: 4),
              const Align(
                alignment: Alignment.centerLeft,
                child: StatusChip(
                  label: 'Chờ lâu nhất',
                  severity: StatusSeverity.attention,
                  compact: true,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              order.items.isEmpty
                  ? 'Chưa có món'
                  : '${formatServings(order.portions, servingLabel)} · ${order.items}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: AppFontSizes.s14,
                  color: AppColors.textPrimary,
                  height: 1.35),
            ),
            const Spacer(),
            const SizedBox(height: 8),
            Text(
              '${order.isPaid ? 'Đã thu tiền' : 'Chưa thu tiền'} · Chờ ${formatWait(waited)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                  color: order.isPaid ? AppColors.statusOk : null,
                  fontWeight: order.isPaid ? FontWeight.w600 : null),
            ),
            const SizedBox(height: 6),
            // Đơn chưa thu tiền thì phải thu trước: nếu cho bấm "Xong", đơn biến mất
            // khỏi danh sách mà bill vẫn mở và chặn đóng ca.
            ForeButton(
              label: order.isPaid ? 'Xong' : 'Thu tiền',
              icon: order.isPaid
                  ? Icons.check_rounded
                  : Icons.payments_outlined,
              variant: ForeButtonVariant.tonal,
              height: 44,
              onPressed: busy ? null : (order.isPaid ? onDone : onOpen),
            ),
          ],
        ),
      ),
    );
  }
}
