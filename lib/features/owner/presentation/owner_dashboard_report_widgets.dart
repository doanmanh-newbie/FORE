part of 'owner_home_screen.dart';

class _RevenueCard extends StatelessWidget {
  const _RevenueCard({required this.data});
  final OwnerDashboardData data;

  @override
  Widget build(BuildContext context) {
    final change = data.salesChangePercent;
    final now = DateTime.now();
    final start = data.businessStart;
    final isToday = start.year == now.year &&
        start.month == now.month &&
        start.day == now.day;
    final changeLabel = change == null
        ? 'Chưa có doanh thu hôm qua để so sánh'
        : '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}% so với hôm qua cùng giờ';
    return ForeCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ForeIconBadge(
            icon: Icons.payments_outlined,
            color: AppColors.brand,
            background: AppColors.accentTint,
            size: 36,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
                isToday
                    ? 'Doanh thu hôm nay'
                    : 'Doanh thu ${start.day}/${start.month}',
                style: AppTextStyles.cardTitle),
          ),
        ]),
        const SizedBox(height: 12),
        Text(formatVnd(data.totalSales),
            style: AppTextStyles.metricXL.copyWith(
              fontFamily: AppFonts.body,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            )),
        const SizedBox(height: 10),
        // Một chuỗi duy nhất cho đọc màn hình; hai viên hiển thị chia tiền mặt / chuyển khoản.
        Semantics(
          label:
              'Tiền mặt ${formatVnd(data.cashSales)} · Chuyển khoản ${formatVnd(data.transferSales)}',
          child: ExcludeSemantics(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              _PayChip(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Tiền mặt ${formatVnd(data.cashSales)}',
              ),
              _PayChip(
                icon: Icons.qr_code_2_rounded,
                label: 'Chuyển khoản ${formatVnd(data.transferSales)}',
              ),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        _ProfitLine(isToday: isToday, start: start),
        const SizedBox(height: 16),
        Divider(height: 1, color: AppColors.cardBorder),
        const SizedBox(height: 14),
        Text('Doanh thu 7 ngày', style: AppTextStyles.captionStrong),
        const SizedBox(height: 8),
        if (data.unavailable.contains('trend'))
          Text('Chưa tải được biểu đồ 7 ngày. Kéo xuống để thử lại.',
              style: AppTextStyles.caption)
        else
          _SalesTrendBars(points: data.recentSales),
        const SizedBox(height: 14),
        _SalesInsights(
            data: data.salesInsights,
            unavailable: data.unavailable.contains('insights')),
        const SizedBox(height: 6),
        Text(changeLabel,
            style: AppTextStyles.caption.copyWith(
              color: change == null
                  ? AppColors.textSecondary
                  : change >= 0
                      ? AppColors.statusHealthy
                      : AppColors.statusCritical,
              fontWeight: change == null ? FontWeight.w400 : FontWeight.w600,
            )),
      ]),
    );
  }
}

class _SalesInsights extends StatelessWidget {
  const _SalesInsights({required this.data, required this.unavailable});
  final Map<String, dynamic> data;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    if (unavailable)
      return Text('Chưa tải được báo cáo món và nhân viên.',
          style: AppTextStyles.caption);
    List<Map<String, dynamic>> rows(String key) =>
        (data[key] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
    final items = rows('items');
    final staff = rows('by_staff');
    final shifts = rows('by_shift');
    final shops = rows('by_shop');
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(label, style: AppTextStyles.caption)),
            Text(value, style: AppTextStyles.captionStrong)
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Món bán chạy và ít bán hôm nay',
          style: AppTextStyles.captionStrong),
      if (items.isEmpty)
        Text('Chưa có món đã thanh toán.', style: AppTextStyles.caption)
      else ...[
        line('Bán chạy · ${items.first['name']}', '${items.first['qty']} phần'),
        line('Ít bán · ${items.last['name']}', '${items.last['qty']} phần'),
      ],
      const SizedBox(height: 8),
      Text('Doanh thu theo nhân viên', style: AppTextStyles.captionStrong),
      if (staff.isEmpty)
        Text('Chưa có giao dịch.', style: AppTextStyles.caption)
      else
        for (final row in staff.take(3))
          line('${row['name']} · ${row['bills']} bill',
              formatVnd((row['revenue'] as num?)?.toInt() ?? 0)),
      const SizedBox(height: 8),
      Text('Doanh thu theo ca', style: AppTextStyles.captionStrong),
      if (shifts.isEmpty)
        Text('Chưa có ca trong khoảng này.', style: AppTextStyles.caption)
      else
        for (final row in shifts.take(3))
          line(
              '${row['staff_name']} · ${formatClock(DateTime.parse(row['opened_at'] as String).toLocal())}',
              formatVnd((row['revenue'] as num?)?.toInt() ?? 0)),
      if (shops.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Doanh thu theo chi nhánh', style: AppTextStyles.captionStrong),
        for (final row in shops)
          line('${row['name']} · ${row['bills']} bill',
              formatVnd((row['revenue'] as num?)?.toInt() ?? 0)),
      ],
    ]);
  }
}

/// Dòng "Lợi nhuận gộp hôm nay": số, "Chưa xác định" (thiếu giá vốn) hoặc "—" (chưa tải được).
class _ProfitLine extends StatelessWidget {
  const _ProfitLine({required this.isToday, required this.start});
  final bool isToday;
  final DateTime start;

  @override
  Widget build(BuildContext context) {
    final dashboard = context.watch<OwnerDashboardController>();
    final profit = dashboard.profit;
    final String value;
    Color color = AppColors.textPrimary;
    if (dashboard.profitUnavailable || profit == null) {
      value = '—';
    } else if (!profit.known) {
      value = 'Chưa xác định';
      color = AppColors.statusAttention;
    } else {
      value = formatVnd(profit.profit!);
    }
    final missing = profit == null || profit.known
        ? const <String>[]
        : profit.missingCostNames;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text(
            isToday
                ? 'Lợi nhuận gộp hôm nay'
                : 'Lợi nhuận gộp ${start.day}/${start.month}',
            style: AppTextStyles.captionStrong,
          ),
        ),
        Text(
          value,
          key: const ValueKey('owner-profit-value'),
          style: AppTextStyles.captionStrong.copyWith(color: color),
        ),
      ]),
      if (missing.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('Thiếu giá vốn: ${missing.join(', ')}',
            style: AppTextStyles.caption),
      ],
    ]);
  }
}

/// Viên nhỏ nền kem: một phương thức thanh toán và số tiền.
class _PayChip extends StatelessWidget {
  const _PayChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: AppColors.brandAccent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.captionStrong),
          ),
        ]),
      );
}

class _SalesTrendBars extends StatelessWidget {
  const _SalesTrendBars({required this.points});

  final List<DailySalesPoint> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return Text('Chưa có dữ liệu 7 ngày.', style: AppTextStyles.caption);
    }
    final maxSales = points.fold<int>(1, (max, point) {
      return point.sales > max ? point.sales : max;
    });
    return SizedBox(
      height: 70,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final point in points)
            Expanded(
              child: Semantics(
                label:
                    '${point.businessStart.day}/${point.businessStart.month}, doanh thu ${formatVnd(point.sales)}',
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: point.sales == 0
                              ? 3
                              : 8 + 42 * point.sales / maxSales,
                          decoration: BoxDecoration(
                            // Cột cũ >= 3:1 với nền thẻ ở cả hai chế độ; hôm nay đậm nhất.
                            color: point.sales == 0
                                ? AppColors.border
                                : point == points.last
                                    ? AppColors.brand
                                    : AppColors.brandAccent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 12,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('${point.businessStart.day}',
                                style: AppTextStyles.micro),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShiftCard extends StatelessWidget {
  const _ShiftCard({required this.shift, required this.onOpenOps});
  final Map<String, dynamic>? shift;
  final VoidCallback onOpenOps;

  @override
  Widget build(BuildContext context) => _InfoCard(
        icon:
            shift == null ? Icons.schedule_outlined : Icons.storefront_outlined,
        iconColor:
            shift == null ? AppColors.textSecondary : AppColors.statusHealthy,
        title: shift == null ? 'Chưa có ca đang mở' : 'Ca đang mở',
        body: shift == null
            ? 'Mở màn hình vận hành để bắt đầu ca.'
            : 'Ca của ${shift!['opened_by_name'] ?? 'nhân viên'} · mở lúc ${formatHm(DateTime.parse(shift!['opened_at'] as String).toLocal())}',
        onTap: onOpenOps,
        showArrow: true,
      );
}

/// Thẻ nổi bật cho ca cần chủ xử lý. Dùng cùng mô hình và chữ với màn Đối soát.
class _FeaturedReportCard extends StatelessWidget {
  const _FeaturedReportCard({
    required this.report,
    required this.onTap,
    this.onCheckStock,
  });

  final ReconcileReport report;
  final VoidCallback onTap;
  final VoidCallback? onCheckStock;

  @override
  Widget build(BuildContext context) {
    final shortItems = report.ingredients
        .where((item) => item.needsAttention && item.isShort)
        .toList(growable: false);
    final top = shortItems.isEmpty ? null : shortItems.first;
    final cash = report.cash;
    final cashLine = cash.hasData && cash.needsAttention
        ? 'Tiền mặt · ${reconcileCashText(cash.variance).toLowerCase()}'
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSizes.cardGap),
      child: HeroCard(
        title: report.title,
        status: StatusChip(
          label: reconcileStatusLabel(report.overall),
          severity: reconcileSeverity(report.overall),
          compact: true,
        ),
        primaryLabel: 'Xem chi tiết đối soát',
        onPrimary: onTap,
        secondaryLabel: 'Kiểm tra kho & hao hụt',
        onSecondary: onCheckStock,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reconcileShiftTime(report.openedAt, report.closedAt),
              style:
                  AppTextStyles.caption.copyWith(color: AppColors.onDarkMuted),
            ),
            const SizedBox(height: 8),
            // Chưa có số ước tính thì không in một tiêu đề lớn "Chưa ước tính": nói thẳng vấn đề.
            if (report.totalImpact > 0) ...[
              Text('Ảnh hưởng ước tính',
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.onDarkMuted)),
              Text(
                reconcileImpactText(report),
                style: AppTextStyles.headline.copyWith(color: AppColors.white),
              ),
            ],
            const SizedBox(height: 6),
            Text(reconcileProblemSummary(report),
                style: AppTextStyles.body.copyWith(color: AppColors.white)),
            if (top != null) ...[
              const SizedBox(height: 4),
              Text(
                '${top.name} · ${reconcileVarianceText(top.adjusted, top.unit)}',
                style: AppTextStyles.body.copyWith(color: AppColors.white),
              ),
              Text(
                'Lý thuyết ${reconcileQty(top.theoretical, top.unit)} · Thực dùng ${reconcileQty(top.actualUsed, top.unit)}',
                style: AppTextStyles.caption
                    .copyWith(color: AppColors.onDarkMuted),
              ),
            ],
            if (cashLine != null) ...[
              const SizedBox(height: 4),
              Text(cashLine,
                  style: AppTextStyles.body.copyWith(color: AppColors.white)),
            ],
            const SizedBox(height: 10),
            StatusChip(
              label: report.handled ? 'Đã xử lý' : 'Chưa xử lý',
              severity: report.handled
                  ? StatusSeverity.healthy
                  : StatusSeverity.attention,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
}
