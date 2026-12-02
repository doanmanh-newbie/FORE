import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:fore/features/assistant/application/assistant_controller.dart';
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
}
