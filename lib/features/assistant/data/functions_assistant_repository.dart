import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/network_errors.dart';
import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';

/// Gọi Edge Function `owner-assistant` bằng phiên đăng nhập hiện tại (JWT của chủ quán).
class FunctionsAssistantRepository implements AssistantRepository {
  FunctionsAssistantRepository(this._client);

  final SupabaseClient _client;

  /// Server nhận tối đa 50 tin (và chỉ dùng 10 tin cuối).
  static const _maxMessages = 20;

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
  Future<VipRequestStatus> requestVip({String? note}) async {
    try {
      final trimmed = note?.trim();
      final data = await _client.rpc<dynamic>(
        'assistant_request_vip',
        params: {
          if (trimmed != null && trimmed.isNotEmpty) 'p_note': trimmed,
        },
      );
      if (data is Map) return VipRequestStatus.parse(data['status']);
      return VipRequestStatus.pending;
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
  Future<VipAdminOverview> vipList() async {
    try {
      final data = await _client.rpc<dynamic>('assistant_vip_list');
      if (data is Map) {
        return VipAdminOverview.fromJson(Map<String, dynamic>.from(data));
      }
      return const VipAdminOverview(requests: [], vips: []);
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
  Future<void> decideVip({
    required String email,
    required bool approve,
    String? note,
  }) async {
    try {
      final trimmed = note?.trim();
      await _client.rpc<dynamic>(
        'assistant_vip_decide',
        params: {
          'p_email': email,
          'p_approve': approve,
          if (trimmed != null && trimmed.isNotEmpty) 'p_note': trimmed,
        },
      );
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
