import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/application/load_phase.dart';
import '../../../core/format.dart';
import '../../../core/errors/failure_messages.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/fore_button.dart';
import '../../../core/widgets/fore_card.dart';
import '../../../core/widgets/notify.dart';
import '../../../core/widgets/screen_header.dart';
import '../../../core/widgets/status_chip.dart';
import '../application/stocktake_controller.dart';
import '../domain/stocktake_models.dart';
import '../domain/stocktake_repository.dart';

/// Phiếu kiểm kê (đầu ca / cuối ca). Không hiện số dự kiến / số tồn của hệ thống.
/// Mỗi dòng có số đếm lần trước để "Dùng lại"; nút "Dùng lại tất cả" điền sẵn mọi dòng,
/// nhân viên chỉ sửa thứ đã thay đổi rồi lưu. Sau khi lưu, dòng hiện "Đã đếm".
class StocktakeScreen extends StatefulWidget {
  const StocktakeScreen(
      {super.key, required this.repository, required this.kind});

  final StocktakeRepository repository;
  final CountKind kind;

  @override
  State<StocktakeScreen> createState() => _StocktakeScreenState();
}

class _StocktakeScreenState extends State<StocktakeScreen> {
  late final StocktakeController _c =
      StocktakeController(widget.repository, widget.kind)..load();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final saved = await guarded(context, _c.saveAll);
    if (saved == null || !mounted) return;
    if (widget.kind == CountKind.close && _c.allDailyCounted) {
      showNotice(context, 'Đã lưu. Đã đếm đủ nguyên liệu cuối ca.');
    } else {
      showNotice(context, 'Đã lưu $saved dòng.');
    }
  }

  // Không hiện thông báo: nó che nút Lưu ở đáy. Ô đã có số và nút đổi thành "Lưu N dòng".
  void _useAllLast() => _c.useAllLast();

  Future<bool> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thoát khi chưa lưu?'),
        content: Text(
            'Còn ${_c.pendingCount} dòng đã nhập nhưng chưa lưu. Thoát thì các số này sẽ mất.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Ở lại')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Thoát')),
        ],
      ),
    );
    return leave ?? false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _c,
        builder: (context, _) => PopScope(
          canPop: !_c.hasPending,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            if (await _confirmLeave() && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: Column(
              children: [
                ScreenHeader(
                  title: 'Kiểm kê ${widget.kind.label.toLowerCase()}',
                  subtitle:
                      'Không đổi thì bấm "Dùng lại" số lần trước, chỉ sửa thứ đã thay đổi.',
                ),
                Expanded(child: _body()),
                _saveBar(),
              ],
            ),
          ),
        ),
      );

  Widget _body() {
    if (_c.phase == LoadPhase.loading && _c.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_c.phase == LoadPhase.error) {
      return ErrorRetry(
          message: _c.failure?.userMessage ?? 'Không tải được phiếu kiểm kê.',
          onRetry: _c.load);
    }
    if (_c.items.isEmpty) {
      return const EmptyState(
        icon: 'assets/icons/package.svg',
        title: 'Chưa có nguyên liệu',
        message: 'Chủ quán cần thêm nguyên liệu trước khi kiểm kê.',
      );
    }
    final dailyItems = _c.dailyItems;
    final weeklyItems = _c.weeklyItems;
    final progress = _c.dailyTotal == 0 ? 1.0 : _c.dailyCounted / _c.dailyTotal;
    return RefreshIndicator(
      onRefresh: _c.load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            sliver: SliverToBoxAdapter(
              // Thẻ tiến độ nền rêu, thanh mù tạt: nhìn lướt là biết còn bao nhiêu.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.moss,
                  borderRadius: BorderRadius.circular(AppSizes.radiusCard),
                ),
                child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                            child: Text('Tiến độ',
                                style: TextStyle(
                                  fontFamily: AppFonts.body,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.white,
                                ))),
                        Text('Đã đếm ${_c.dailyCounted}/${_c.dailyTotal}',
                            style: const TextStyle(
                              fontFamily: AppFonts.body,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.mustard,
                            )),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 10,
                        backgroundColor:
                            AppColors.white.withValues(alpha: 0.15),
                        color: AppColors.mustard,
                      ),
                    ),
                  ],
                ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            sliver: SliverToBoxAdapter(
                child: Text('Cần đếm', style: AppTextStyles.sectionHeading)),
          ),
          if (_c.reusable.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              sliver: SliverToBoxAdapter(
                child: ForeButton(
                  label:
                      'Dùng lại tất cả số lần trước (${_c.reusable.length})',
                  icon: Icons.history_rounded,
                  variant: ForeButtonVariant.tonal,
                  onPressed: _c.busy ? null : _useAllLast,
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _row(dailyItems[index]),
                childCount: dailyItems.length,
              ),
            ),
          ),
          if (weeklyItems.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kiểm theo tuần',
                        style: AppTextStyles.sectionHeading),
                    const SizedBox(height: 2),
                    Text('Chỉ cần đếm mỗi tuần.',
                        style: AppTextStyles.caption),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _row(weeklyItems[index]),
                  childCount: weeklyItems.length,
                ),
              ),
            ),
          ] else
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _row(CountItem item) {
    final needs = _c.needsInput(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _CountRow(
        // Đổi khóa khi chuyển giữa "nhập" và "đã đếm" để ô nhập luôn trống, không giữ số cũ.
        key: ValueKey('${item.id}:$needs'),
        item: item,
        needsInput: needs,
        draft: _c.draftOf(item.id),
        enabled: !_c.busy,
        onChanged: (v) => _c.setDraft(item.id, v),
        onRecount: () => _c.startRecount(item),
        onUseLast: () => _c.useLast(item),
      ),
    );
  }

  Widget _saveBar() => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.cardBorder)),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadowMedium.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: ForeButton(
              label: _c.hasPending
                  ? 'Lưu ${_c.pendingCount} dòng'
                  : 'Nhập số để lưu',
              onPressed: _c.hasPending && !_c.busy ? _save : null,
            ),
          ),
        ),
      );
}

class _CountRow extends StatefulWidget {
  const _CountRow({
    super.key,
    required this.item,
    required this.needsInput,
    required this.draft,
    required this.enabled,
    required this.onChanged,
    required this.onRecount,
    required this.onUseLast,
  });

  final CountItem item;
  final bool needsInput;

  /// Số đang nhập của dòng (có thể do "Dùng lại" điền vào).
  final int? draft;
  final bool enabled;
  final ValueChanged<int?> onChanged;
  final VoidCallback onRecount;
  final VoidCallback onUseLast;

  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  late final _field =
      TextEditingController(text: widget.draft == null ? '' : '${widget.draft}');

  @override
  void didUpdateWidget(_CountRow old) {
    super.didUpdateWidget(old);
    // Số được điền từ ngoài (nút "Dùng lại"): đưa vào ô nhập.
    final d = widget.draft;
    if (d != null && int.tryParse(_field.text) != d) _field.text = '$d';
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return ForeCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Row(
        children: [
          // Nguyên liệu quan trọng: icon đỏ; đã đếm: icon xanh; còn lại: xanh lá.
          ForeIconBadge(
            icon: widget.needsInput
                ? Icons.inventory_2_outlined
                : Icons.check_rounded,
            size: 36,
            color: !widget.needsInput
                ? AppColors.statusHealthy
                : item.important
                    ? AppColors.statusCritical
                    : AppColors.brandAccent,
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    fontSize: AppFontSizes.s16,
                    fontWeight:
                        item.important ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                    item.important
                        ? 'Quan trọng · ${item.unitLabel}'
                        : item.unitLabel,
                    style: AppTextStyles.caption),
                if (widget.needsInput && item.lastQty != null)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          'Lần trước: ${item.lastQty} ${item.unitLabel}'
                          '${item.lastAt == null ? '' : ' · ${formatDayMonth(item.lastAt!)}'}',
                          style: AppTextStyles.caption),
                      TextButton(
                        onPressed: widget.enabled ? widget.onUseLast : null,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.brand,
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Dùng lại'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: widget.needsInput
                ? TextField(
                    controller: _field,
                    enabled: widget.enabled,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(9)
                    ],
                    textAlign: TextAlign.end,
                    style: AppTextStyles.number,
                    onChanged: (t) => widget.onChanged(int.tryParse(t)),
                    decoration: InputDecoration(
                      hintText: '0',
                      suffixText: item.unitLabel,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      const StatusChip(
                        label: 'Đã đếm',
                        severity: StatusSeverity.healthy,
                        compact: true,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: TextButton(
                          onPressed: widget.enabled ? widget.onRecount : null,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.brand,
                            backgroundColor: AppColors.navIndicator,
                            shape: const StadiumBorder(),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('Đếm lại'),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
