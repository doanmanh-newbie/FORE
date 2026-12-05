import 'dart:async';
import 'dart:typed_data';

import 'package:fore/features/assistant/domain/assistant_models.dart';
import 'package:fore/features/assistant/domain/assistant_repository.dart';

/// Repository trợ lý giả cho test: trả [reply], hoặc ném [failure]; [gate] giữ lời gọi lại.
class FakeAssistantRepository implements AssistantRepository {
  AssistantReply reply = const AssistantReply(
    answer: 'Hôm nay ghi 3 lần hao hụt, tổng 412.000đ.',
    sources: [
      AssistantSource(
          code: AssistantSourceCode.khoHaoHut, label: 'Kho → Hao hụt'),
    ],
    facts: [AssistantFact(label: 'hao hụt hôm nay', value: '412.000đ')],
    verified: true,
  );
  AssistantFailure? failure;
  Completer<void>? gate;
  bool access = true;
  bool isAdmin = false;
  bool hasEmail = true;
  VipRequestStatus requestStatus = VipRequestStatus.none;
  int pendingCount = 0;
  int dailyLimit = 50;
  List<VipRequestEntry> vipRequests = [];
  List<VipEmailEntry> vipEmails = [];
  List<AssistantConversation> remoteConversations = [];
  String? lastRequestNote;
  String? lastDecidedEmail;
  bool? lastDecidedApprove;
  int calls = 0;
  List<AssistantTurn> lastHistory = const [];

  @override
  Future<AssistantAccessStatus> accessStatus() async => AssistantAccessStatus(
        allowed: access,
        isAdmin: isAdmin,
        requestStatus: requestStatus,
        hasEmail: hasEmail,
        pendingCount: pendingCount,
      );

  @override
  Future<VipRequestStatus> requestVip({String? note}) async {
    lastRequestNote = note;
    if (failure != null) throw failure!;
    requestStatus = VipRequestStatus.pending;
    pendingCount++;
    return requestStatus;
  }

  @override
  Future<VipAdminOverview> vipList() async => VipAdminOverview(
        requests: List.unmodifiable(vipRequests),
        vips: List.unmodifiable(vipEmails),
        dailyLimit: dailyLimit,
      );

  @override
  Future<int> approveAllVip() async {
    final pending = vipRequests
        .where((r) => r.status == VipRequestStatus.pending)
        .map((r) => r.email)
        .toList();
    for (final email in pending) {
      await decideVip(email: email, approve: true);
    }
    return pending.length;
  }

  @override
  Future<void> setDailyLimit(int limit) async {
    dailyLimit = limit;
  }

  @override
  Future<List<AssistantConversation>> listConversations() async =>
      List.unmodifiable(remoteConversations);

  @override
  Future<void> saveConversation(AssistantConversation conversation) async {
    remoteConversations = [
      conversation,
      ...remoteConversations.where((c) => c.id != conversation.id),
    ];
  }

  @override
  Future<void> deleteConversation(String id) async {
    remoteConversations =
        remoteConversations.where((c) => c.id != id).toList();
  }

  @override
  Future<void> clearConversations() async {
    remoteConversations = [];
  }

  InvoiceOcrResult ocrResult = const InvoiceOcrResult(lines: []);
  String dailyBriefMessage = 'Doanh thu hôm nay 1.200.000đ (20 bill).';
  int dailyBriefCalls = 0;

  @override
  Future<InvoiceOcrResult> scanInvoice({
    required Uint8List bytes,
    required String mimeType,
    required List<Map<String, String>> ingredients,
  }) async {
    if (failure != null) throw failure!;
    return ocrResult;
  }

  @override
  Future<String> sendDailyBrief() async {
    dailyBriefCalls++;
    if (failure != null) throw failure!;
    return dailyBriefMessage;
  }

  @override
  Future<void> decideVip({
    required String email,
    required bool approve,
    String? note,
  }) async {
    lastDecidedEmail = email;
    lastDecidedApprove = approve;
    vipRequests = [
      for (final r in vipRequests)
        if (r.email == email)
          VipRequestEntry(
            email: r.email,
            shopName: r.shopName,
            requesterName: r.requesterName,
            note: r.note,
            status:
                approve ? VipRequestStatus.approved : VipRequestStatus.rejected,
          )
        else
          r,
    ];
    if (approve) {
      if (!vipEmails.any((v) => v.email == email)) {
        vipEmails = [...vipEmails, VipEmailEntry(email: email, note: note ?? 'đã duyệt')];
      }
    } else {
      vipEmails = vipEmails.where((v) => v.email != email).toList();
    }
    pendingCount =
        vipRequests.where((r) => r.status == VipRequestStatus.pending).length;
  }

  @override
  Future<AssistantReply> ask(List<AssistantTurn> history) async {
    calls++;
    lastHistory = List.of(history);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return reply;
  }
}
