import 'package:flutter/foundation.dart';

import '../domain/owner_dashboard_models.dart';
import '../data/owner_dashboard_repository.dart';

/// Điều phối tải/làm mới dữ liệu dùng chung cho các màn chủ quán.
class OwnerDashboardController extends ChangeNotifier {
  OwnerDashboardController(this._repository);

  final OwnerDashboardDataSource _repository;

  OwnerDashboardData? data;

  /// Lợi nhuận gộp hôm nay; `null` khi chưa tải xong hoặc [profitUnavailable].
  OwnerProfit? profit;
  bool profitUnavailable = false;
  Object? failure;
  bool loading = true;
  bool refreshing = false;
  bool _disposed = false;
  int _generation = 0;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load({bool refresh = false}) async {
    if (_disposed) return;
    if (data == null) {
      loading = true;
    } else if (refresh) {
      refreshing = true;
    }
    failure = null;
    final generation = ++_generation;
    notifyListeners();
    // Lợi nhuận tải song song; lỗi của nó không làm hỏng dashboard.
    final start = ownerBusinessStart(DateTime.now());
    final profitRequest = _repository
        .loadProfit(start, start.add(const Duration(days: 1)))
        .then<OwnerProfit?>((value) => value)
        .catchError((Object _) => null);
    try {
      final loaded = await _repository.load();
      final loadedProfit = await profitRequest;
      if (!_disposed && generation == _generation) {
        data = loaded;
        profit = loadedProfit;
        profitUnavailable = loadedProfit == null;
      }
    } catch (error) {
      if (!_disposed && generation == _generation) failure = error;
    } finally {
      // Lần tải cũ về sau lần mới thì bỏ qua, không ghi đè và không tắt loading của lần mới.
      if (!_disposed && generation == _generation) {
        loading = false;
        refreshing = false;
        notifyListeners();
      }
    }
  }

  Future<void> saveReview(
      OwnerShiftReport report, bool handled, String? note) async {
    await _repository.setShiftReview('${report.shift['id']}', handled, note);
    await load(refresh: true);
  }

  Future<void> markNotificationsRead(
      Iterable<OwnerNotification> notices) async {
    final keys = notices
        .where((notice) => !notice.read)
        .map((notice) => notice.id)
        .toList();
    if (keys.isEmpty) return;
    await _repository.markNotificationsRead(keys);
    await load(refresh: true);
  }
}
