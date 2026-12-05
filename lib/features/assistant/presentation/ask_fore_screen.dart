import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/design/spacing.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../auth/application/session_controller.dart';
import '../application/assistant_controller.dart';
import '../data/assistant_history_store.dart';
import '../domain/assistant_models.dart';
import '../domain/assistant_repository.dart';
import 'assistant_destination.dart';

/// Tên route của màn Hỏi Fore (nút nổi ẩn khi đang ở màn này).
const askForeRouteName = 'ask_fore';

/// Câu cố định khi chủ quán bấm nút "Rà soát hôm nay".
const reviewQuestion = 'Rà soát hôm nay: việc nào tôi cần xử lý ngay?';

const _suggestions = [
  'Tôi sử dụng app như thế nào?',
  'Không có thời gian mò từng chức năng',
  'Hiện tại tôi có mấy quán?',
  'Hôm nay tôi cần kiểm tra gì?',
  'Tóm tắt quán hôm nay',
  'Fore giúp mình được gì?',
  'Hôm nay lãi bao nhiêu?',
  'Hôm nay hao hụt bao nhiêu?',
  'Ca nào cần xử lý?',
  'Tuần này bán tốt hơn tuần trước không?',
  'Món nào biên lãi đang thấp?',
];

/// Màn hội thoại "Hỏi Fore" của chủ quán (mẫu A), lưu lịch sử trên thiết bị theo quán.
class AskForeScreen extends StatelessWidget {
  const AskForeScreen({super.key, this.historyStore});

  final AssistantHistoryStore? historyStore;

  static Route<void> route() => MaterialPageRoute<void>(
        settings: const RouteSettings(name: askForeRouteName),
        builder: (_) => const AskForeScreen(),
      );

  String _historyKey(BuildContext context) {
    try {
      final state = context.read<SessionController>().state;
      if (state is SessionReady && state.profile.shopId.isNotEmpty) {
        return state.profile.shopId;
      }
    } on ProviderNotFoundException {
      return 'default';
    }
    return 'default';
  }

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<AssistantController>(
        create: (context) => AssistantController(
          context.read<AssistantRepository>(),
          historyStore: historyStore ?? AssistantHistoryStore.prefs(),
          historyKey: _historyKey(context),
        )..load(),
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

  Future<void> _openVipAdminSheet(
    BuildContext context,
    AssistantController controller,
  ) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _VipApprovalSheet(controller: controller),
      );

  Future<void> _openConversationsSheet(
    BuildContext context,
    AssistantController controller,
  ) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ConversationListSheet(controller: controller),
      );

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
        actions: [
          if (controller.isAdmin)
            TextButton.icon(
              key: const ValueKey('ask-fore-vip-admin'),
              onPressed: () => _openVipAdminSheet(context, controller),
              icon: const Icon(Icons.verified_user_outlined, size: 18),
              label: Text(
                controller.pendingVipCount > 0
                    ? 'Duyệt VIP (${controller.pendingVipCount})'
                    : 'Duyệt VIP',
              ),
            ),
          if (!controller.locked) ...[
            IconButton(
              key: const ValueKey('ask-fore-history'),
              tooltip: 'Danh sách đoạn chat',
              icon: const Icon(Icons.history_rounded),
              onPressed: () => _openConversationsSheet(context, controller),
            ),
            IconButton(
              key: const ValueKey('ask-fore-new-chat'),
              tooltip: 'Đoạn chat mới',
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: turns.isEmpty || controller.sending
                  ? null
                  : controller.startNewChat,
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: controller.locked
            ? _VipLockView(controller: controller)
            : Column(children: [
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(AppSizes.pagePadding,
                        AppSizes.pageTopPadding, AppSizes.pagePadding, 12),
                    children: [
                      _ReviewButton(
                        sending: controller.sending,
                        onPressed: () => _send(reviewQuestion),
                      ),
                      if (turns.isEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final text in _suggestions)
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(text,
                                  style: AppTextStyles.captionStrong),
                              onPressed:
                                  controller.sending ? null : () => _send(text),
                            ),
                        ]),
                      ],
                      const SizedBox(height: 16),
                      for (final turn in turns)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: turn.fromUser
                              ? _UserBubble(text: turn.text)
                              : _ReplyCard(reply: turn.reply!),
                        ),
                      AnimatedSwitcher(
                        duration: Motion.of(
                            context, const Duration(milliseconds: 180)),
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
                  onPaste: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = data?.text;
                    if (text == null || text.isEmpty) return;
                    final current = _input.text;
                    final selection = _input.selection;
                    if (selection.isValid && selection.start >= 0) {
                      final next = current.replaceRange(
                          selection.start, selection.end, text);
                      _input.value = TextEditingValue(
                        text: next,
                        selection: TextSelection.collapsed(
                            offset: selection.start + text.length),
                      );
                    } else {
                      final next = '$current$text';
                      _input.value = TextEditingValue(
                        text: next,
                        selection: TextSelection.collapsed(offset: next.length),
                      );
                    }
                  },
                  onSend: () => _send(_input.text),
                ),
              ]),
      ),
    );
  }
}

class _ReviewButton extends StatelessWidget {
  const _ReviewButton({required this.sending, required this.onPressed});
  final bool sending;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const ValueKey('ask-fore-review'),
          onPressed: sending ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.brand,
            foregroundColor: AppColors.onInk,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radiusTile),
            ),
          ),
          icon: const Icon(Icons.fact_check_outlined, size: 20),
          label: const Text('Rà soát hôm nay'),
        ),
      );
}

class _ConversationListSheet extends StatelessWidget {
  const _ConversationListSheet({required this.controller});
  final AssistantController controller;

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)} ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final items = controller.conversations;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSizes.pagePadding, 16, AppSizes.pagePadding, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text('Danh sách đoạn chat',
                            style: AppTextStyles.cardTitle),
                      ),
                      if (items.isNotEmpty)
                        TextButton(
                          key: const ValueKey('ask-fore-clear-all'),
                          onPressed: controller.sending
                              ? null
                              : () async {
                                  await controller.clearHistory();
                                  if (context.mounted) {
                                    Navigator.of(context).pop();
                                  }
                                },
                          child: const Text('Xóa tất cả'),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('ask-fore-sheet-new'),
                        onPressed: controller.sending
                            ? null
                            : () {
                                controller.startNewChat();
                                Navigator.of(context).pop();
                              },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Đoạn chat mới'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text('Chưa có đoạn chat nào được lưu.',
                              style: AppTextStyles.caption),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final conv = items[index];
                            final active =
                                conv.id == controller.activeConversationId;
                            return Material(
                              color: active
                                  ? AppColors.accentTint
                                  : AppColors.surface,
                              borderRadius:
                                  BorderRadius.circular(AppSizes.radius),
                              child: ListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppSizes.radius),
                                  side: BorderSide(
                                    color: active
                                        ? AppColors.brand
                                        : AppColors.cardBorder,
                                  ),
                                ),
                                title: Text(
                                  conv.title.isEmpty
                                      ? 'Cuộc trò chuyện'
                                      : conv.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodyStrong,
                                ),
                                subtitle: Text(
                                  '${_formatTime(conv.updatedAt)} · ${conv.turns.length} tin nhắn',
                                  style: AppTextStyles.caption,
                                ),
                                trailing: IconButton(
                                  key: ValueKey('ask-fore-del-${conv.id}'),
                                  tooltip: 'Xóa đoạn chat',
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 20),
                                  onPressed: controller.sending
                                      ? null
                                      : () => controller
                                          .deleteConversation(conv.id),
                                ),
                                onTap: () {
                                  controller.openConversation(conv.id);
                                  Navigator.of(context).pop();
                                },
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
}

class _VipLockView extends StatefulWidget {
  const _VipLockView({required this.controller});
  final AssistantController controller;

  @override
  State<_VipLockView> createState() => _VipLockViewState();
}

class _VipLockViewState extends State<_VipLockView> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final pending = c.requestStatus == VipRequestStatus.pending;
    final rejected = c.requestStatus == VipRequestStatus.rejected;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSizes.pagePadding),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppSizes.radiusTile),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.accentTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.lock_outline_rounded,
                    size: 28, color: AppColors.brand),
              ),
              const SizedBox(height: 16),
              Text('Hỏi Fore là tính năng VIP',
                  textAlign: TextAlign.center, style: AppTextStyles.cardTitle),
              const SizedBox(height: 8),
              Text('Nạp VIP 50.000đ để sử dụng',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyStrong
                      .copyWith(color: AppColors.brand)),
              const SizedBox(height: 12),
              if (!c.hasEmail)
                Text(
                  'Tài khoản đăng nhập bằng số điện thoại chưa có email để mở khóa VIP.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                )
              else if (pending) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.accentTint,
                    borderRadius: BorderRadius.circular(AppSizes.radius),
                  ),
                  child: Text(
                    'Đã gửi yêu cầu mở VIP — đang chờ admin duyệt.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.captionStrong
                        .copyWith(color: AppColors.brand),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('ask-fore-refresh-vip'),
                    onPressed: c.refreshAccess,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Kiểm tra lại'),
                  ),
                ),
              ] else ...[
                Text(
                  rejected
                      ? 'Yêu cầu trước chưa được duyệt. Bạn có thể gửi lại bên dưới.'
                      : 'Gửi yêu cầu mở VIP để quản trị viên xác nhận nhanh.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ask-fore-vip-note'),
                  controller: _note,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    hintText: 'Ghi chú (tuỳ chọn, vd: Đã chuyển 50k)',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('ask-fore-request-vip'),
                    onPressed: c.requestingVip
                        ? null
                        : () => c.requestVip(note: _note.text),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      foregroundColor: AppColors.onInk,
                    ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      c.requestingVip
                          ? 'Đang gửi yêu cầu…'
                          : 'Gửi yêu cầu mở VIP',
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  key: const ValueKey('ask-fore-refresh-vip'),
                  onPressed: c.refreshAccess,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Kiểm tra lại'),
                ),
              ],
              if (c.vipMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  c.vipMessage!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.statusCritical),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _VipApprovalSheet extends StatefulWidget {
  const _VipApprovalSheet({required this.controller});
  final AssistantController controller;

  @override
  State<_VipApprovalSheet> createState() => _VipApprovalSheetState();
}

class _VipApprovalSheetState extends State<_VipApprovalSheet> {
  final _emailInput = TextEditingController();
  final _limitInput = TextEditingController();
  VipAdminOverview? _overview;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _emailInput.dispose();
    _limitInput.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.controller.loadVipAdminList();
      if (!mounted) return;
      _limitInput.text = '${data.dailyLimit}';
      setState(() {
        _overview = data;
        _loading = false;
      });
    } on AssistantFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _error = f.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Không tải được danh sách yêu cầu VIP.';
        _loading = false;
      });
    }
  }

  Future<void> _saveLimit() async {
    if (_busy) return;
    final parsed = int.tryParse(_limitInput.text.trim());
    if (parsed == null || parsed < 1 || parsed > 10000) {
      setState(() => _error = 'Giới hạn ngày phải từ 1 đến 10.000.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.setDailyLimit(parsed);
      if (!mounted) return;
      await _reload();
    } on AssistantFailure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(String email, bool approve) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.controller.decideVip(email: email, approve: approve);
      if (!mounted) return;
      _emailInput.clear();
      await _reload();
    } on AssistantFailure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approveAll() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final count = await widget.controller.approveAllVip();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã duyệt $count yêu cầu VIP.')),
      );
      await _reload();
    } on AssistantFailure catch (f) {
      if (!mounted) return;
      setState(() => _error = f.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final pendingCount = overview?.requests
            .where((r) => r.status == VipRequestStatus.pending)
            .length ??
        0;
    // Theme app cho nút Filled/Outlined rộng vô hạn; bảng này đặt nút trong Row nên cần rộng theo nội dung.
    final theme = Theme.of(context);
    const fitWidth =
        WidgetStatePropertyAll(Size(0, AppSizes.controlHeight));
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: (theme.filledButtonTheme.style ?? const ButtonStyle())
              .copyWith(minimumSize: fitWidth),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: (theme.outlinedButtonTheme.style ?? const ButtonStyle())
              .copyWith(minimumSize: fitWidth),
        ),
      ),
      child: _buildPanel(context, overview, pendingCount),
    );
  }

  Widget _buildPanel(
      BuildContext context, VipAdminOverview? overview, int pendingCount) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            AppSizes.pagePadding, 16, AppSizes.pagePadding, 16 + bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child:
                      Text('Duyệt yêu cầu VIP', style: AppTextStyles.cardTitle),
                ),
                IconButton(
                  tooltip: 'Làm mới',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _loading || _busy ? null : _reload,
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ask-fore-admin-email'),
                    controller: _emailInput,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      hintText: 'Thêm nhanh email VIP…',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('ask-fore-admin-add'),
                  onPressed: _busy
                      ? null
                      : () {
                          final e = _emailInput.text.trim();
                          if (e.isNotEmpty) _decide(e, true);
                        },
                  child: const Text('Mở VIP'),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ask-fore-admin-limit'),
                    controller: _limitInput,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Giới hạn lượt/quán/ngày',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey('ask-fore-admin-save-limit'),
                  onPressed: _busy ? null : _saveLimit,
                  child: const Text('Lưu giới hạn'),
                ),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey('ask-fore-send-brief'),
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() {
                            _busy = true;
                            _error = null;
                          });
                          try {
                            final msg =
                                await widget.controller.sendDailyBrief();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Đã gửi push: $msg')),
                            );
                          } on AssistantFailure catch (f) {
                            if (mounted) setState(() => _error = f.message);
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                  icon:
                      const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('Gửi bản tin cuối ngày (Push)'),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!,
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.statusCritical)),
              ],
              const SizedBox(height: 12),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (overview != null)
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    Row(children: [
                      Expanded(
                        child: Text('Yêu cầu mở VIP',
                            style: AppTextStyles.captionStrong),
                      ),
                      if (pendingCount > 0)
                        FilledButton.icon(
                          key: const ValueKey('vip-approve-all'),
                          onPressed: _busy ? null : _approveAll,
                          icon: const Icon(Icons.done_all_rounded, size: 18),
                          label: Text('Duyệt tất cả ($pendingCount)'),
                        ),
                    ]),
                    const SizedBox(height: 6),
                    if (overview.requests.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text('Chưa có yêu cầu nào.',
                            style: AppTextStyles.caption),
                      )
                    else
                      for (final r in overview.requests)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius:
                                BorderRadius.circular(AppSizes.radius),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.email,
                                      style: AppTextStyles.bodyStrong),
                                  if (r.requesterName.isNotEmpty ||
                                      r.shopName.isNotEmpty)
                                    Text(
                                      [
                                        if (r.requesterName.isNotEmpty)
                                          r.requesterName,
                                        if (r.shopName.isNotEmpty) r.shopName,
                                      ].join(' · '),
                                      style: AppTextStyles.caption,
                                    ),
                                  if (r.note.isNotEmpty)
                                    Text('Ghi chú: ${r.note}',
                                        style: AppTextStyles.caption),
                                  Text(
                                    switch (r.status) {
                                      VipRequestStatus.pending => 'Chờ duyệt',
                                      VipRequestStatus.approved => 'Đã duyệt',
                                      VipRequestStatus.rejected => 'Đã từ chối',
                                      VipRequestStatus.none => '',
                                    },
                                    style: AppTextStyles.captionStrong.copyWith(
                                      color:
                                          r.status == VipRequestStatus.pending
                                              ? AppColors.statusAttention
                                              : r.status ==
                                                      VipRequestStatus.approved
                                                  ? AppColors.brand
                                                  : AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (r.status != VipRequestStatus.approved)
                              FilledButton(
                                key: ValueKey('vip-approve-${r.email}'),
                                onPressed:
                                    _busy ? null : () => _decide(r.email, true),
                                child: const Text('Chấp nhận'),
                              ),
                            if (r.status == VipRequestStatus.pending)
                              TextButton(
                                key: ValueKey('vip-reject-${r.email}'),
                                onPressed: _busy
                                    ? null
                                    : () => _decide(r.email, false),
                                child: const Text('Từ chối'),
                              ),
                          ]),
                        ),
                    const SizedBox(height: 8),
                    Text('Email đang có VIP (${overview.vips.length})',
                        style: AppTextStyles.captionStrong),
                    const SizedBox(height: 6),
                    for (final v in overview.vips)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(v.email, style: AppTextStyles.body),
                        subtitle: v.note.isEmpty
                            ? null
                            : Text(v.note, style: AppTextStyles.caption),
                        trailing: TextButton(
                          key: ValueKey('vip-revoke-${v.email}'),
                          onPressed:
                              _busy ? null : () => _decide(v.email, false),
                          child: const Text('Gỡ VIP'),
                        ),
                      ),
                  ]),
                ),
            ],
          ),
        ),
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
          child: SelectableText(text,
              style: AppTextStyles.body.copyWith(color: AppColors.onInk)),
        ),
      );
}

class _ReplyCard extends StatelessWidget {
  const _ReplyCard({required this.reply});
  final AssistantReply reply;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: reply.plainAnswer));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, 72),
          content: Text('Đã sao chép câu trả lời'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSizes.cardPadding),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSizes.radiusTile),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!reply.verified) ...[
              Icon(Icons.warning_amber_rounded,
                  size: 20,
                  color: AppColors.statusAttention,
                  semanticLabel: 'Chưa kiểm được con số'),
              const SizedBox(width: 8),
            ],
            Expanded(child: _AnswerBody(reply: reply)),
            IconButton(
              key: const ValueKey('ask-fore-copy'),
              tooltip: 'Sao chép',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: const Icon(Icons.copy_rounded, size: 18),
              color: AppColors.textMuted,
              onPressed: () => _copy(context),
            ),
          ]),
          if (reply.facts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final fact in reply.facts) _FactChip(fact: fact),
            ]),
          ],
          for (final source in reply.sources
              .where((s) => !reply.inlineCodes.contains(s.code))) ...[
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text('Nguồn: ${source.label}',
                    style: AppTextStyles.caption),
              ),
              TextButton(
                onPressed: () => openAssistantDestination(
                  context,
                  source.code,
                  target: source.target,
                ),
                child: const Text('Mở'),
              ),
            ]),
          ],
        ]),
      );
}

/// Nội dung câu trả lời: dòng thường hiện như văn bản; dòng có mã màn (một bước hướng dẫn)
/// có nút "Mở" ngay bên phải để chủ quán làm theo bước đó luôn.
class _AnswerBody extends StatelessWidget {
  const _AnswerBody({required this.reply});
  final AssistantReply reply;

  @override
  Widget build(BuildContext context) {
    final lines = reply.lines;
    if (reply.inlineCodes.isEmpty) {
      return SelectableText(reply.plainAnswer, style: AppTextStyles.body);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          if (line.code == null)
            if (line.text.trim().isEmpty)
              const SizedBox(height: 6)
            else
              SelectableText(line.text, style: AppTextStyles.body)
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: SelectableText(line.text, style: AppTextStyles.body),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: ValueKey('ask-fore-step-open-${line.code!.wire}'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: () => openAssistantDestination(
                      context,
                      line.code!,
                      target: reply.sourceFor(line.code!)?.target,
                    ),
                    child: Text(
                      'Mở ${reply.sourceFor(line.code!)?.label ?? ''}'.trim(),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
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
    required this.onPaste,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onPaste;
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
            key: const ValueKey('ask-fore-paste'),
            tooltip: 'Dán',
            icon: const Icon(Icons.content_paste_rounded),
            color: AppColors.textMuted,
            onPressed: sending ? null : onPaste,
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
