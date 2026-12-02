import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/assistant/application/assistant_controller.dart';
import 'package:fore/features/assistant/data/assistant_history_store.dart';
import 'package:fore/features/assistant/domain/assistant_models.dart';
import 'package:fore/features/assistant/domain/assistant_repository.dart';

import '../../support/fake_assistant_repository.dart';

void main() {
  test('gửi câu hỏi → thêm tin người dùng và câu trả lời', () async {
    final repo = FakeAssistantRepository();
    final controller = AssistantController(repo);
    await controller.send('hôm nay hao hụt bao nhiêu?');
    expect(controller.turns.length, 2);
    expect(controller.turns.first.fromUser, isTrue);
    expect(controller.turns.last.reply?.answer, repo.reply.answer);
    expect(controller.sending, isFalse);
    expect(repo.calls, 1);
  });

  test('lỗi AI_BUSY → câu tiếng Việt, tin người dùng còn', () async {
    final repo = FakeAssistantRepository()
      ..failure = const AssistantFailure(
          'AI_BUSY', 'Trợ lý đang bận, thử lại sau ít phút.');
    final controller = AssistantController(repo);
    await controller.send('hôm nay lãi bao nhiêu?');
    expect(controller.error, 'Trợ lý đang bận, thử lại sau ít phút.');
    expect(controller.turns.length, 1);
    expect(controller.turns.single.text, 'hôm nay lãi bao nhiêu?');
    expect(controller.sending, isFalse);
  });

  test('câu trống không gọi repository; đang gửi thì bỏ qua', () async {
    final gate = Completer<void>();
    final repo = FakeAssistantRepository()..gate = gate;
    final controller = AssistantController(repo);
    await controller.send('   ');
    expect(repo.calls, 0);

    final first = controller.send('câu 1');
    expect(controller.sending, isTrue);
    await controller.send('câu 2');
    expect(repo.calls, 1);
    gate.complete();
    await first;
    expect(controller.turns.length, 2);
  });

  test('AssistantReply.fromJson bỏ nguồn có mã lạ', () {
    final reply = AssistantReply.fromJson({
      'answer': 'Hôm nay 412.000đ.',
      'sources': [
        {'code': 'kho_hao_hut', 'label': 'Kho → Hao hụt'},
        {'code': 'man_la', 'label': 'Lạ'},
      ],
      'facts': [
        {'label': 'hao hụt hôm nay', 'value': '412.000đ'},
      ],
      'verified': true,
    });
    expect(reply.sources.map((s) => s.code), [AssistantSourceCode.khoHaoHut]);
    expect(reply.facts.single.value, '412.000đ');
    expect(reply.verified, isTrue);
  });

  test('lịch sử gửi đi gồm các lượt trước và câu mới', () async {
    final repo = FakeAssistantRepository();
    final controller = AssistantController(repo);
    await controller.send('câu 1');
    await controller.send('câu 2');
    expect(repo.lastHistory.map((t) => t.fromUser), [true, false, true]);
    expect(assistantMessages(repo.lastHistory).last,
        {'role': 'user', 'text': 'câu 2'});
  });

  test('hasAccess false → locked true; ask ném VIP_REQUIRED → locked bật',
      () async {
    final lockedRepo = FakeAssistantRepository()..access = false;
    final lockedController = AssistantController(lockedRepo);
    await lockedController.load();
    expect(lockedController.locked, isTrue);

    final repo = FakeAssistantRepository()
      ..failure = AssistantFailure.fromCode('VIP_REQUIRED');
    final controller = AssistantController(repo);
    await controller.load();
    expect(controller.locked, isFalse);
    await controller.send('hôm nay bán bao nhiêu?');
    expect(controller.locked, isTrue);
  });

  test('mỗi lần load bắt đầu đoạn chat mới, lưu danh sách và mở lại/xóa được',
      () async {
    final store = AssistantHistoryStore.memory();
    final repo = FakeAssistantRepository();
    final first = AssistantController(repo, historyStore: store, historyKey: 's1');
    await first.load();
    await first.send('hôm nay hao hụt bao nhiêu?');
    expect(first.turns.length, 2);
    expect(first.conversations.length, 1);

    // Lần mở lại mới → khung chat trống (đoạn mới), nhưng đoạn cũ còn trong danh sách.
    final second = AssistantController(repo, historyStore: store, historyKey: 's1');
    await second.load();
    expect(second.turns, isEmpty);
    expect(second.conversations.length, 1);
    expect(second.conversations.first.title, 'hôm nay hao hụt bao nhiêu?');

    second.openConversation(second.conversations.first.id);
    expect(second.turns.length, 2);
    expect(second.turns.last.reply?.answer, repo.reply.answer);

    second.startNewChat();
    expect(second.turns, isEmpty);

    await second.clearHistory();
    expect(second.conversations, isEmpty);

    final third = AssistantController(repo, historyStore: store, historyKey: 's1');
    await third.load();
    expect(third.conversations, isEmpty);
  });

  test('gửi yêu cầu VIP, kiểm tra lại khi được duyệt, và admin duyệt',
      () async {
    final repo = FakeAssistantRepository()
      ..access = false
      ..vipRequests = [
        const VipRequestEntry(
          email: 'ban@test.vn',
          shopName: 'Quán Bạn',
          note: 'đã chuyển 50k',
        ),
      ];
    final controller = AssistantController(repo);
    await controller.load();
    expect(controller.locked, isTrue);
    expect(controller.requestStatus, VipRequestStatus.none);

    await controller.requestVip(note: 'đã chuyển 50k');
    expect(repo.lastRequestNote, 'đã chuyển 50k');
    expect(controller.requestStatus, VipRequestStatus.pending);

    repo.access = true;
    await controller.refreshAccess();
    expect(controller.locked, isFalse);

    repo.isAdmin = true;
    await controller.decideVip(email: 'ban@test.vn', approve: true);
    expect(repo.lastDecidedEmail, 'ban@test.vn');
    expect(repo.lastDecidedApprove, isTrue);
    expect(controller.pendingVipCount, 0);

    await controller.setDailyLimit(250);
    expect(repo.dailyLimit, 250);
  });

  test('đồng bộ danh sách đoạn chat từ cloud khi mở trên máy khác', () async {
    final repo = FakeAssistantRepository()
      ..remoteConversations = [
        AssistantConversation(
          id: 'remote-1',
          title: 'Doanh thu hôm qua?',
          updatedAt: DateTime.utc(2026, 12, 2, 10),
          turns: const [
            AssistantTurn(fromUser: true, text: 'Doanh thu hôm qua?'),
            AssistantTurn(fromUser: false, text: '1.500.000đ'),
          ],
        ),
      ];
    final controller = AssistantController(
      repo,
      historyStore: AssistantHistoryStore.memory(),
      historyKey: 'shop-1',
    );
    await controller.load();
    expect(controller.turns, isEmpty);
    expect(controller.conversations.single.id, 'remote-1');
  });
}
