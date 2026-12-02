import 'package:flutter/foundation.dart';

import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';

/// Hội thoại Hỏi Fore trong bộ nhớ (không lưu lên server; đóng màn là mất).
class AssistantController extends ChangeNotifier {
  AssistantController(this._repository);

  final AssistantRepository _repository;
  final List<AssistantTurn> _turns = [];
  bool _sending = false;
  String? _error;
  bool _disposed = false;

  List<AssistantTurn> get turns => List.unmodifiable(_turns);
  bool get sending => _sending;
  String? get error => _error;

  Future<void> send(String text) async {
    final question = text.trim();
    if (question.isEmpty || _sending || _disposed) return;
    _turns.add(AssistantTurn(fromUser: true, text: question));
    _sending = true;
    _error = null;
    notifyListeners();
    try {
      final reply = await _repository.ask(List.unmodifiable(_turns));
      if (_disposed) return;
      _turns.add(
          AssistantTurn(fromUser: false, text: reply.answer, reply: reply));
    } on AssistantFailure catch (failure) {
      if (_disposed) return;
      _error = failure.message;
    } catch (_) {
      if (_disposed) return;
      _error = AssistantFailure.fromCode('AI_UNAVAILABLE').message;
    } finally {
      if (!_disposed) {
        _sending = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
