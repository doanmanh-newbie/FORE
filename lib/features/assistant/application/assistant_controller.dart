import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/assistant_history_store.dart';
import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';

/// Hội thoại Hỏi Fore (lưu cục bộ trên thiết bị qua [AssistantHistoryStore] nếu được cấp).
class AssistantController extends ChangeNotifier {
  AssistantController(
    this._repository, {
    AssistantHistoryStore? historyStore,
    String historyKey = 'default',
  })  : _historyStore = historyStore,
        _historyKey = historyKey;

  final AssistantRepository _repository;
  final AssistantHistoryStore? _historyStore;
  final String _historyKey;
  final List<AssistantTurn> _turns = [];
  List<AssistantConversation> _conversations = const [];
  String? _activeConversationId;
  int _idSeq = 0;
  bool _sending = false;
  bool _locked = false;
  bool _isAdmin = false;
  bool _hasEmail = true;
  VipRequestStatus _requestStatus = VipRequestStatus.none;
  int _pendingVipCount = 0;
  bool _requestingVip = false;
  String? _vipMessage;
  String? _error;
  bool _disposed = false;

  List<AssistantTurn> get turns => List.unmodifiable(_turns);
  List<AssistantConversation> get conversations =>
      List.unmodifiable(_conversations);
  String? get activeConversationId => _activeConversationId;
  bool get sending => _sending;
  bool get locked => _locked;
  bool get isAdmin => _isAdmin;
  bool get hasEmail => _hasEmail;
  VipRequestStatus get requestStatus => _requestStatus;
  int get pendingVipCount => _pendingVipCount;
  bool get requestingVip => _requestingVip;
  String? get vipMessage => _vipMessage;
  String? get error => _error;

  Future<void> load() async {
    if (_disposed) return;
    if (_historyStore != null) {
      final local = await _historyStore.loadConversations(_historyKey);
      if (_disposed) return;
      if (local.isNotEmpty) {
        _conversations = local;
        notifyListeners();
      }
    }
    final remoteFuture = _repository.listConversations();
    await refreshAccess();
    final remote = await remoteFuture;
    if (_disposed || remote.isEmpty) return;
    final merged = <String, AssistantConversation>{
      for (final c in _conversations) c.id: c,
    };
    for (final c in remote) {
      final existing = merged[c.id];
      if (existing == null || c.updatedAt.isAfter(existing.updatedAt)) {
        merged[c.id] = c;
      }
    }
    final sorted = merged.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _conversations = sorted;
    if (_historyStore != null) {
      for (final c in remote) {
        await _historyStore.saveConversation(_historyKey, c);
      }
    }
    if (!_disposed) notifyListeners();
  }

  /// Bắt đầu đoạn chat mới trống (giữ nguyên các đoạn chat cũ trong danh sách).
  void startNewChat() {
    if (_sending || _disposed) return;
    _activeConversationId = null;
    _turns.clear();
    _error = null;
    notifyListeners();
  }

  /// Mở lại một đoạn chat cũ từ danh sách.
  void openConversation(String id) {
    if (_sending || _disposed) return;
    final found = _conversations.where((c) => c.id == id);
    if (found.isEmpty) return;
    final conv = found.first;
    _activeConversationId = conv.id;
    _turns
      ..clear()
      ..addAll(conv.turns);
    _error = null;
    notifyListeners();
  }

  Future<void> deleteConversation(String id) async {
    if (_sending || _disposed) return;
    _conversations = _conversations.where((c) => c.id != id).toList();
    if (_activeConversationId == id) {
      _activeConversationId = null;
      _turns.clear();
      _error = null;
    }
    notifyListeners();
    await _historyStore?.deleteConversation(_historyKey, id);
    await _repository.deleteConversation(id);
  }

  Future<void> refreshAccess() async {
    if (_disposed) return;
    try {
      final status = await _repository.accessStatus();
      if (_disposed) return;
      _locked = !status.allowed;
      _isAdmin = status.isAdmin;
      _hasEmail = status.hasEmail;
      _requestStatus = status.requestStatus;
      _pendingVipCount = status.pendingCount;
      _vipMessage = null;
    } catch (_) {
      if (_disposed) return;
      _locked = false;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> requestVip({String? note}) async {
    if (_requestingVip || _disposed) return;
    _requestingVip = true;
    _vipMessage = null;
    notifyListeners();
    try {
      final status = await _repository.requestVip(note: note);
      if (_disposed) return;
      _requestStatus = status;
      if (status == VipRequestStatus.approved) {
        _locked = false;
      }
    } on AssistantFailure catch (failure) {
      if (_disposed) return;
      _vipMessage = failure.message;
    } catch (_) {
      if (_disposed) return;
      _vipMessage = AssistantFailure.fromCode('AI_UNAVAILABLE').message;
    } finally {
      if (!_disposed) {
        _requestingVip = false;
        notifyListeners();
      }
    }
  }

  Future<VipAdminOverview> loadVipAdminList() => _repository.vipList();

  Future<void> decideVip({
    required String email,
    required bool approve,
    String? note,
  }) async {
    await _repository.decideVip(email: email, approve: approve, note: note);
    await refreshAccess();
  }

  Future<int> approveAllVip() async {
    final count = await _repository.approveAllVip();
    await refreshAccess();
    return count;
  }

  Future<void> setDailyLimit(int limit) => _repository.setDailyLimit(limit);

  Future<String> sendDailyBrief() => _repository.sendDailyBrief();

  Future<void> clearHistory() async {
    if (_sending || _disposed) return;
    _activeConversationId = null;
    _turns.clear();
    _conversations = const [];
    _error = null;
    notifyListeners();
    await _historyStore?.clearAll(_historyKey);
    await _repository.clearConversations();
  }

  Future<void> _saveCurrentConversation() async {
    if (_turns.isEmpty) return;
    final id = _activeConversationId ??=
        'c_${DateTime.now().microsecondsSinceEpoch}_${++_idSeq}';
    final firstUser = _turns.firstWhere(
      (t) => t.fromUser && t.text.trim().isNotEmpty,
      orElse: () => _turns.first,
    );
    final conv = AssistantConversation(
      id: id,
      title: AssistantHistoryStore.titleFromQuestion(firstUser.text),
      updatedAt: DateTime.now(),
      turns: List.unmodifiable(_turns),
    );
    _conversations = [conv, ..._conversations.where((c) => c.id != id)];
    if (!_disposed) notifyListeners();
    await _historyStore?.saveConversation(_historyKey, conv);
    await _repository.saveConversation(conv);
  }

  Future<void> send(String text) async {
    final question = text.trim();
    if (question.isEmpty || _sending || _locked || _disposed) return;
    _turns.add(AssistantTurn(fromUser: true, text: question));
    _sending = true;
    _error = null;
    notifyListeners();
    unawaited(_saveCurrentConversation());
    try {
      final reply = await _repository.ask(List.unmodifiable(_turns));
      if (_disposed) return;
      _turns.add(
          AssistantTurn(fromUser: false, text: reply.answer, reply: reply));
      await _saveCurrentConversation();
    } on AssistantFailure catch (failure) {
      if (_disposed) return;
      if (failure.code == 'VIP_REQUIRED') {
        _locked = true;
        _error = null;
      } else {
        _error = failure.message;
      }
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
