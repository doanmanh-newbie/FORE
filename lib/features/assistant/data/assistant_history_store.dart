import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/assistant_models.dart';

/// Lưu danh sách các đoạn chat Hỏi Fore trên thiết bị (SharedPreferences) hoặc trong bộ nhớ (test).
class AssistantHistoryStore {
  AssistantHistoryStore._({Map<String, String>? memory}) : _memory = memory;

  factory AssistantHistoryStore.prefs() => AssistantHistoryStore._();
  factory AssistantHistoryStore.memory() => AssistantHistoryStore._(memory: {});

  static const _v2Prefix = 'assistant.conversations.v2.';
  static const _v1Prefix = 'assistant.history.v1.';
  static const _maxConversations = 30;
  static const _maxTurns = 50;

  final Map<String, String>? _memory;

  String _v2Key(String key) => '$_v2Prefix${key.isEmpty ? 'default' : key}';
  String _v1Key(String key) => '$_v1Prefix${key.isEmpty ? 'default' : key}';

  Future<String?> _readRaw(String storageKey) async {
    if (_memory != null) return _memory[storageKey];
    return (await SharedPreferences.getInstance()).getString(storageKey);
  }

  Future<void> _writeRaw(String storageKey, String value) async {
    if (_memory != null) {
      _memory[storageKey] = value;
    } else {
      await (await SharedPreferences.getInstance())
          .setString(storageKey, value);
    }
  }

  Future<void> _removeRaw(String storageKey) async {
    if (_memory != null) {
      _memory.remove(storageKey);
    } else {
      await (await SharedPreferences.getInstance()).remove(storageKey);
    }
  }

  Future<List<AssistantConversation>> loadConversations(String key) async {
    final raw = await _readRaw(_v2Key(key));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final list = [
            for (final item in decoded)
              if (item is Map)
                AssistantConversation.fromJson(Map<String, dynamic>.from(item)),
          ].where((c) => c.id.isNotEmpty && c.turns.isNotEmpty).toList();
          list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          return list;
        }
      } catch (_) {}
    }

    // Chuyển dữ liệu cũ (1 đoạn đơn) sang danh sách đoạn chat nếu có.
    final legacyRaw = await _readRaw(_v1Key(key));
    if (legacyRaw == null || legacyRaw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(legacyRaw);
      if (decoded is! List) return const [];
      final turns = [
        for (final item in decoded)
          if (item is Map)
            AssistantTurn.fromJson(Map<String, dynamic>.from(item)),
      ];
      if (turns.isEmpty) return const [];
      final firstUser = turns.firstWhere(
        (t) => t.fromUser && t.text.trim().isNotEmpty,
        orElse: () => turns.first,
      );
      final migrated = AssistantConversation(
        id: 'legacy_${DateTime.now().millisecondsSinceEpoch}',
        title: titleFromQuestion(firstUser.text),
        updatedAt: DateTime.now(),
        turns: turns,
      );
      await _writeAll(key, [migrated]);
      await _removeRaw(_v1Key(key));
      return [migrated];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveConversation(
    String key,
    AssistantConversation conversation,
  ) async {
    final existing = List<AssistantConversation>.of(
      await loadConversations(key),
    );
    existing.removeWhere((c) => c.id == conversation.id);
    final cappedTurns = conversation.turns.length > _maxTurns
        ? conversation.turns.sublist(conversation.turns.length - _maxTurns)
        : conversation.turns;
    existing.insert(0, conversation.copyWith(turns: cappedTurns));
    if (existing.length > _maxConversations) {
      existing.removeRange(_maxConversations, existing.length);
    }
    await _writeAll(key, existing);
  }

  Future<void> deleteConversation(String key, String conversationId) async {
    final existing = List<AssistantConversation>.of(
      await loadConversations(key),
    );
    existing.removeWhere((c) => c.id == conversationId);
    await _writeAll(key, existing);
  }

  Future<void> clearAll(String key) async {
    await _removeRaw(_v2Key(key));
    await _removeRaw(_v1Key(key));
  }

  Future<void> _writeAll(
    String key,
    List<AssistantConversation> list,
  ) async {
    if (list.isEmpty) {
      await _removeRaw(_v2Key(key));
      return;
    }
    final raw = jsonEncode([for (final c in list) c.toJson()]);
    await _writeRaw(_v2Key(key), raw);
  }

  static String titleFromQuestion(String text) {
    final clean = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.length <= 48) return clean;
    return '${clean.substring(0, 48)}…';
  }
}
