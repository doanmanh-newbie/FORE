import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/design/spacing.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../application/assistant_controller.dart';
import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';
import 'assistant_destination.dart';

/// Tên route của màn Hỏi Fore (nút nổi ẩn khi đang ở màn này).
const askForeRouteName = 'ask_fore';

const _suggestions = [
  'Hôm nay lãi bao nhiêu?',
  'Hôm nay hao hụt bao nhiêu?',
  'Hôm nay có nhân viên mới không?',
  'Ca nào cần xử lý?',
];

/// Màn hội thoại "Hỏi Fore" của chủ quán (mẫu A). Hội thoại chỉ nằm trong bộ nhớ.
class AskForeScreen extends StatelessWidget {
  const AskForeScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
        settings: const RouteSettings(name: askForeRouteName),
        builder: (_) => const AskForeScreen(),
      );

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<AssistantController>(
        create: (context) =>
            AssistantController(context.read<AssistantRepository>()),
        child: const _AskForeView(),
      );
}

class _AskForeView extends StatefulWidget {
  const _AskForeView();

  @override
  State<_AskForeView> createState() => _AskForeViewState();
}

class _AskForeViewState extends State<_AskForeView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final controller = context.read<AssistantController>();
    if (controller.sending || text.trim().isEmpty) return;
    _input.clear();
    final sending = controller.send(text);
    _scrollToEnd();
    await sending;
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: Motion.of(context, const Duration(milliseconds: 220)),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AssistantController>();
    final turns = controller.turns;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Hỏi Fore'),
        leading: IconButton(
          tooltip: 'Đóng',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding,
                  AppSizes.pageTopPadding, AppSizes.pagePadding, 12),
              children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final text in _suggestions)
                    ActionChip(
                      label: Text(text, style: AppTextStyles.captionStrong),
                      onPressed:
                          controller.sending ? null : () => _send(text),
                    ),
                ]),
                const SizedBox(height: 16),
                for (final turn in turns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: turn.fromUser
                        ? _UserBubble(text: turn.text)
                        : _ReplyCard(reply: turn.reply!),
                  ),
                AnimatedSwitcher(
                  duration:
                      Motion.of(context, const Duration(milliseconds: 180)),
                  child: controller.sending
                      ? Padding(
                          key: const ValueKey('ask-fore-typing'),
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text('Fore đang tra dữ liệu…',
                              style: AppTextStyles.caption),
                        )
                      : const SizedBox.shrink(),
                ),
                if (controller.error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(controller.error!,
                        style: AppTextStyles.caption
                            .copyWith(color: AppColors.statusCritical)),
                  ),
              ],
            ),
          ),
          _InputBar(
            controller: _input,
            sending: controller.sending,
            onSend: () => _send(_input.text),
          ),
        ]),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(AppSizes.radiusTile),
          ),
          child: Text(text,
              style: AppTextStyles.body.copyWith(color: AppColors.onInk)),
        ),
      );
}

class _ReplyCard extends StatelessWidget {
  const _ReplyCard({required this.reply});
  final AssistantReply reply;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSizes.cardPadding),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSizes.radiusTile),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!reply.verified) ...[
              Icon(Icons.warning_amber_rounded,
                  size: 20,
                  color: AppColors.statusAttention,
                  semanticLabel: 'Chưa kiểm được con số'),
              const SizedBox(width: 8),
            ],
            Expanded(child: Text(reply.answer, style: AppTextStyles.body)),
          ]),
          if (reply.facts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final fact in reply.facts) _FactChip(fact: fact),
            ]),
          ],
          for (final source in reply.sources) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text('Nguồn: ${source.label}',
                    style: AppTextStyles.caption),
              ),
              TextButton(
                onPressed: () => openAssistantDestination(context, source.code),
                child: const Text('Mở'),
              ),
            ]),
          ],
        ]),
      );
}

class _FactChip extends StatelessWidget {
  const _FactChip({required this.fact});
  final AssistantFact fact;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.accentTint,
          borderRadius: BorderRadius.circular(AppSizes.radius),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(fact.value, style: AppTextStyles.bodyStrong),
          Text(fact.label, style: AppTextStyles.caption),
        ]),
      );
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(
            AppSizes.pagePadding, 8, AppSizes.pagePadding - 8, 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.cardBorder)),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: controller,
              maxLength: 1000,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: const InputDecoration(
                hintText: 'Hỏi về quán của bạn…',
                counterText: '',
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('ask-fore-send'),
            tooltip: 'Gửi',
            icon: const Icon(Icons.send_rounded),
            color: AppColors.brand,
            onPressed: sending ? null : onSend,
          ),
        ]),
      );
}
