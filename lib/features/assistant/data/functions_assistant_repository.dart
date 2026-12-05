import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/network_errors.dart';
import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';

/// Gọi Edge Function `owner-assistant` và các RPC trợ lý bằng phiên đăng nhập hiện tại.
class FunctionsAssistantRepository implements AssistantRepository {
  FunctionsAssistantRepository(this._client);

  final SupabaseClient _client;

  /// Server nhận tối đa 50 tin (và chỉ dùng 10 tin cuối).
  static const _maxMessages = 20;

  Future<T> _runRpc<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (error) {
      throw AssistantFailure.fromCode(error.message);
    } catch (error) {
      if (looksLikeNetworkError(error)) {
        throw AssistantFailure.fromCode('NETWORK');
      }
      throw AssistantFailure.fromCode('AI_UNAVAILABLE');
    }
  }

  @override
  Future<AssistantAccessStatus> accessStatus() async {
    try {
      final data = await _client.rpc<dynamic>('assistant_access');
      if (data is Map) {
        return AssistantAccessStatus.fromJson(Map<String, dynamic>.from(data));
      }
      return const AssistantAccessStatus(allowed: true);
    } on PostgrestException catch (error) {
      if (error.message == 'OWNER_ONLY' || error.message == 'NOT_LOGGED_IN') {
        return const AssistantAccessStatus(allowed: false);
      }
      return const AssistantAccessStatus(allowed: true);
    } catch (_) {
      // Lỗi mạng khi kiểm tra: tạm coi như mở, server vẫn chặn thật khi gửi câu hỏi.
      return const AssistantAccessStatus(allowed: true);
    }
  }

  @override
  Future<VipRequestStatus> requestVip({String? note}) => _runRpc(() async {
        final trimmed = note?.trim();
        final data = await _client.rpc<dynamic>(
          'assistant_request_vip',
          params: {
            if (trimmed != null && trimmed.isNotEmpty) 'p_note': trimmed,
          },
        );
        if (data is Map) return VipRequestStatus.parse(data['status']);
        return VipRequestStatus.pending;
      });

  @override
  Future<VipAdminOverview> vipList() => _runRpc(() async {
        final data = await _client.rpc<dynamic>('assistant_vip_list');
        if (data is Map) {
          return VipAdminOverview.fromJson(Map<String, dynamic>.from(data));
        }
        return const VipAdminOverview(requests: [], vips: []);
      });

  @override
  Future<void> decideVip({
    required String email,
    required bool approve,
    String? note,
  }) =>
      _runRpc(() async {
        final trimmed = note?.trim();
        await _client.rpc<dynamic>(
          'assistant_vip_decide',
          params: {
            'p_email': email,
            'p_approve': approve,
            if (trimmed != null && trimmed.isNotEmpty) 'p_note': trimmed,
          },
        );
      });

  @override
  Future<int> approveAllVip() => _runRpc(() async {
        final data =
            await _client.rpc<dynamic>('assistant_vip_approve_all');
        if (data is Map && data['approved'] is num) {
          return (data['approved'] as num).toInt();
        }
        return 0;
      });

  @override
  Future<void> setDailyLimit(int limit) => _runRpc(() async {
        await _client.rpc<dynamic>(
          'admin_set_config',
          params: {
            'p_key': 'assistant_daily_limit',
            'p_value': limit,
          },
        );
      });

  @override
  Future<List<AssistantConversation>> listConversations() async {
    try {
      final data = await _client.rpc<dynamic>(
        'assistant_conversations_list',
        params: {'p_limit': 30},
      );
      if (data is! List) return const [];
      return [
        for (final row in data)
          if (row is Map)
            AssistantConversation.fromJson(Map<String, dynamic>.from(row)),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveConversation(AssistantConversation conversation) async {
    try {
      await _client.rpc<dynamic>(
        'assistant_conversation_save',
        params: {
          'p_id': conversation.id,
          'p_title': conversation.title,
          'p_turns': [for (final t in conversation.turns) t.toJson()],
          'p_updated_at': conversation.updatedAt.toUtc().toIso8601String(),
        },
      );
    } catch (_) {
      // Lỗi mạng/RPC: giữ bản lưu cục bộ trên thiết bị, không làm gián đoạn hội thoại.
    }
  }

  @override
  Future<void> deleteConversation(String id) async {
    try {
      await _client.rpc<dynamic>(
        'assistant_conversation_delete',
        params: {'p_id': id},
      );
    } catch (_) {}
  }

  @override
  Future<void> clearConversations() async {
    try {
      await _client.rpc<dynamic>('assistant_conversations_clear');
    } catch (_) {}
  }

  @override
  Future<InvoiceOcrResult> scanInvoice({
    required Uint8List bytes,
    required String mimeType,
    required List<Map<String, String>> ingredients,
  }) async {
    try {
      final response = await _client.functions.invoke(
        'owner-assistant',
        body: {
          'mode': 'ocr_invoice',
          'image_base64': base64Encode(bytes),
          'mime_type': mimeType,
          'ingredients': ingredients,
        },
      );
      final data = response.data;
      if (data is! Map) throw AssistantFailure.fromCode('AI_UNAVAILABLE');
      return InvoiceOcrResult.fromJson(Map<String, dynamic>.from(data));
    } on AssistantFailure {
      rethrow;
    } on FunctionException catch (error) {
      final details = error.details;
      final code = details is Map ? '${details['error']}' : '';
      throw AssistantFailure.fromCode(
          error.status == 403 && code.isEmpty ? 'OWNER_ONLY' : code);
    } catch (error) {
      if (looksLikeNetworkError(error)) {
        throw AssistantFailure.fromCode('NETWORK');
      }
      throw AssistantFailure.fromCode('AI_UNAVAILABLE');
    }
  }

  @override
  Future<String> sendDailyBrief() => _runRpc(() async {
        final data = await _client.rpc<dynamic>('assistant_send_daily_brief');
        if (data is Map && data['body'] is String) {
          return data['body'] as String;
        }
        return 'Đã xếp thông báo tổng kết cuối ngày.';
      });

  @override
  Future<AssistantReply> ask(List<AssistantTurn> history) async {
    final recent = history.length > _maxMessages
        ? history.sublist(history.length - _maxMessages)
        : history;
    try {
      final response = await _client.functions.invoke(
        'owner-assistant',
        body: {'messages': assistantMessages(recent)},
      );
      final data = response.data;
      if (data is! Map) throw AssistantFailure.fromCode('AI_UNAVAILABLE');
      return AssistantReply.fromJson(Map<String, dynamic>.from(data));
    } on AssistantFailure {
      rethrow;
    } on FunctionException catch (error) {
      final details = error.details;
      final code = details is Map ? '${details['error']}' : '';
      throw AssistantFailure.fromCode(
          error.status == 403 && code.isEmpty ? 'OWNER_ONLY' : code);
    } catch (error) {
      if (looksLikeNetworkError(error)) {
        throw AssistantFailure.fromCode('NETWORK');
      }
      throw AssistantFailure.fromCode('AI_UNAVAILABLE');
    }
  }
}
