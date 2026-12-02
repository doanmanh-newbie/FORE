import 'package:flutter/foundation.dart';

/// Yêu cầu đổi tab ở trang chủ của chủ quán từ bất kỳ đâu (ví dụ nút "Mở" của Hỏi Fore).
/// Trang chủ lắng nghe, `take()` yêu cầu, quay về trang đầu rồi đổi tab.
class OwnerTabRequests extends ChangeNotifier {
  int? _pending;
  String? _target;

  int? get pending => _pending;
  String? get target => _target;

  void request(int tab, {String? target}) {
    _pending = tab;
    _target = target;
    notifyListeners();
  }

  /// Lấy và xóa yêu cầu đang chờ.
  int? take() {
    final tab = _pending;
    _pending = null;
    return tab;
  }

  String? takeTarget() {
    final t = _target;
    _target = null;
    return t;
  }
}
