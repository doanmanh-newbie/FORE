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
