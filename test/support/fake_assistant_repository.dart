import 'dart:async';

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
  int calls = 0;
  List<AssistantTurn> lastHistory = const [];

  @override
  Future<AssistantReply> ask(List<AssistantTurn> history) async {
    calls++;
    lastHistory = List.of(history);
    if (gate != null) await gate!.future;
    if (failure != null) throw failure!;
    return reply;
  }
}
