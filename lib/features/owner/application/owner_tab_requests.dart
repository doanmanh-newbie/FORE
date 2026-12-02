import 'package:flutter/foundation.dart';

/// Yêu cầu đổi tab ở trang chủ của chủ quán từ bất kỳ đâu (ví dụ nút "Mở" của Hỏi Fore).
/// Trang chủ lắng nghe, `take()` yêu cầu, quay về trang đầu rồi đổi tab.
class OwnerTabRequests extends ChangeNotifier {
  int? _pending;

  int? get pending => _pending;

  void request(int tab) {
    _pending = tab;
    notifyListeners();
  }

  /// Lấy và xóa yêu cầu đang chờ.
  int? take() {
    final tab = _pending;
    _pending = null;
    return tab;
  }
}
