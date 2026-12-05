import 'dart:typed_data';

import 'assistant_models.dart';

/// Hỏi trợ lý Hỏi Fore. [history] gồm mọi lượt, lượt cuối là câu hỏi mới của chủ quán.
/// Lỗi luôn là [AssistantFailure].
abstract interface class AssistantRepository {
  Future<AssistantAccessStatus> accessStatus();
  Future<VipRequestStatus> requestVip({String? note});
  Future<VipAdminOverview> vipList();
  Future<void> decideVip({
    required String email,
    required bool approve,
    String? note,
  });

  /// Duyệt mọi yêu cầu VIP đang chờ; trả số email vừa được mở.
  Future<int> approveAllVip();
  Future<void> setDailyLimit(int limit);
  Future<List<AssistantConversation>> listConversations();
  Future<void> saveConversation(AssistantConversation conversation);
  Future<void> deleteConversation(String id);
  Future<void> clearConversations();
  Future<InvoiceOcrResult> scanInvoice({
    required Uint8List bytes,
    required String mimeType,
    required List<Map<String, String>> ingredients,
  });
  Future<String> sendDailyBrief();
  Future<AssistantReply> ask(List<AssistantTurn> history);
}

/// Đổi lịch sử sang body `messages` của Edge Function (tối đa 10 tin cuối được server dùng).
List<Map<String, String>> assistantMessages(List<AssistantTurn> history) => [
      for (final turn in history)
        {'role': turn.fromUser ? 'user' : 'assistant', 'text': turn.text},
    ];
