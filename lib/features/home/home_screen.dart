import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_routes.dart';
import '../../core/data/rpc_client.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/failure_messages.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/adaptive_nav.dart';
import '../../core/widgets/fore_header.dart';
import '../../core/widgets/ops_icon.dart';
import '../../core/format.dart';
import '../../core/realtime/live_feed.dart';
import '../../core/realtime/live_sync_controller.dart';
import '../../core/telemetry/telemetry_repository.dart';
import '../auth/application/session_controller.dart';
import '../auth/domain/auth_models.dart';
import '../inventory/data/rpc_inventory_repository.dart';
import '../inventory/presentation/cash_screen.dart';
import '../inventory/presentation/staff_kho_home.dart';
import '../inventory/presentation/waste_screen.dart';
import '../more/more_view.dart';
import '../settings/domain/settings_models.dart';
import '../settings/domain/settings_repository.dart';
import '../sales/application/table_map_controller.dart';
import '../sales/application/takeaway_controller.dart';
import '../sales/data/rpc_sales_repository.dart';
import '../sales/presentation/bill_screen.dart';
import '../sales/presentation/paid_bills_screen.dart';
import '../../core/widgets/fore_sheet.dart';
import '../../core/widgets/notify.dart';
import '../sales/presentation/tables_view.dart';
import '../sales/presentation/takeaway_view.dart';
import '../shift/operations/application/ops_shift_controller.dart';
import '../shift/operations/data/rpc_ops_shift_repository.dart';
import '../shift/operations/presentation/close_shift_view.dart';
import '../shift/operations/presentation/no_shift_view.dart';
import '../shop/presentation/shop_switcher.dart';
import '../stocktake/data/rpc_stocktake_repository.dart';
import '../stocktake/domain/stocktake_models.dart';
import '../stocktake/presentation/stocktake_screen.dart';

/// Khung chính sau khi đăng nhập: đầu trang (tên quán, người dùng, trạng thái ca), 5 tab và thanh điều hướng.
///   0 Trang chủ (bản đồ bàn, hoặc "Chưa mở ca")   1 Mang đi   2 Kho   3 Đóng ca   4 Thêm
/// Chưa có ca thì Mang đi, Kho, Đóng ca bị khóa.
///
/// Giữ nguyên chữ ký `HomeScreen({super.key})` nên không cần sửa route. `rpc` chỉ để thay thế khi cần thử.
class OpsHomeScreen extends StatefulWidget {
  const OpsHomeScreen({super.key, this.rpc, this.onBackToManagement});

  final RpcClient? rpc;
  final VoidCallback? onBackToManagement;

  @override
  State<OpsHomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<OpsHomeScreen>
    with WidgetsBindingObserver {
  static const _tablesRefresh = Duration(seconds: 15);
  static const _shiftRefresh = Duration(seconds: 30);

  late final RpcClient _rpc = widget.rpc ?? context.read<RpcClient>();
  late final _shiftRepo = RpcOpsShiftRepository(_rpc);
  late final _salesRepo = RpcSalesRepository(_rpc);
  late final _stockRepo = RpcStocktakeRepository(_rpc);
  late final _inventoryRepo = RpcInventoryRepository(_rpc);

  late final OpsShiftController _shift = OpsShiftController(_shiftRepo,
      telemetry: context.read<TelemetryRepository?>() ??
          const NoopTelemetryRepository());
  late final TableMapController _tables = TableMapController(_salesRepo);
  late final TakeawayController _takeaway = TakeawayController(_salesRepo);

  int _tab = 0;
  bool _hadShift = false;

  /// Quyền theo vai trò của người đang dùng tại quán hiện tại (`null` = chưa tải / không có repo).
  MyPermissions? _perms;
  String? _permsShop;
  bool _loadingPerms = false;
  Timer? _shiftTimer;

  /// Realtime cho ca và bill (có [LiveFeed] trong cây widget, tức là app thật).
  /// Khi kênh đang `live` thì tắt tải lại theo giờ; mất kết nối thì bật lại làm dự phòng.
  LiveSyncController? _live;

  /// Báo cho màn bill đang mở: tập mã bill vừa đổi, hoặc `null` = tải lại mọi bill.
  final _billUpdates = StreamController<Set<String>?>.broadcast();

  bool get _isLive => _live?.isLive ?? false;
  bool _pollingTables = false;
  bool _pollingTakeaway = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shift.addListener(_onShiftChanged);
    _shift.load();
    _syncTimers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPermsShop();
    final feed = context.read<LiveFeed?>();
    // Test cũ / chưa cấu hình realtime: giữ tải lại theo giờ.
    if (feed == null) return;
    _live ??= LiveSyncController(
      feed,
      onShiftChanged: _onLiveShift,
      onBillsChanged: _onLiveBills,
      onResync: _onLiveResync,
    )..addListener(_onLiveStatus);
    // Đổi quán thì nghe quán mới (start() bỏ qua nếu vẫn là quán cũ).
    final session = Provider.of<SessionController?>(context);
    final state = session?.state;
    _live!.start(state is SessionReady ? state.profile.shopId : null);
  }

  /// Tải quyền của tôi. Gọi lại khi đổi quán, quay lại app, hoặc mở tab Kho / Thêm
  /// để chủ đổi quyền là có hiệu lực mà không cần đăng nhập lại.
  Future<void> _loadPerms() async {
    final repo = context.read<SettingsRepository?>();
    if (repo == null || _loadingPerms) return;
    _loadingPerms = true;
    try {
      final p = await repo.myPermissions();
      if (mounted) setState(() => _perms = p);
    } catch (e) {
      debugPrint('Fore: không tải được quyền: $e');
    } finally {
      _loadingPerms = false;
    }
  }

  void _syncPermsShop() {
    final state = Provider.of<SessionController?>(context)?.state;
    final shop = state is SessionSignedIn ? state.profile.shopId : null;
    if (shop == _permsShop) return;
    _permsShop = shop;
    _perms = null;
    if (shop != null) Future.microtask(_loadPerms);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shiftTimer?.cancel();
    _live?.removeListener(_onLiveStatus);
    _live?.dispose(); // gỡ kênh realtime
    _billUpdates.close();
    _shift.removeListener(_onShiftChanged);
    _shift.dispose();
    _tables.dispose();
    _takeaway.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _live?.reconnectNow();
      _shift.load();
      _loadPerms();
      if (_shift.hasOpenShift) {
        _tables.load();
        _takeaway.load();
      }
    }
  }

  /// Ca vừa mở (ở máy này hoặc máy khác) thì tải bàn và đơn; ca vừa đóng thì về tab an toàn và dừng làm mới.
  void _onShiftChanged() {
    final has = _shift.hasOpenShift;
    if (has == _hadShift) return;
    _hadShift = has;
    if (has) {
      _tables.load();
      _takeaway.load();
    } else if (_tab != 4) {
      _tab = 0;
    }
    _syncTimers();
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- realtime
  void _onLiveShift() {
    if (!mounted) return;
    if (!_shift.busy) _shift.load();
    if (_shift.closeStatus != null) _shift.loadCloseStatus();
  }

  void _onLiveBills(Set<String> billIds) {
    if (!mounted || !_shift.hasOpenShift) return;
    if (!_tables.busy) _tables.load();
    if (!_takeaway.busy) _takeaway.load();
    if (_shift.closeStatus != null) _shift.loadCloseStatus();
    if (!_billUpdates.isClosed) _billUpdates.add(billIds);
  }

  /// Vừa kết nối (lại): tải lại tất cả để bù thay đổi bị lỡ lúc mất kết nối.
  void _onLiveResync() {
    if (!mounted) return;
    _shift.load();
    if (_shift.hasOpenShift) {
      _tables.load();
      _takeaway.load();
    }
    if (!_billUpdates.isClosed) _billUpdates.add(null);
  }

  void _onLiveStatus() {
    _syncTimers();
    if (mounted) setState(() {});
  }

  /// Tải lại theo giờ CHỈ khi không có realtime (chưa kết nối, mất kết nối, test cũ).
  void _syncTimers() {
    final poll = !_isLive;
    if (poll) {
      _shiftTimer ??= Timer.periodic(_shiftRefresh, (_) {
        if (!_shift.busy) _shift.load();
      });
    } else {
      _shiftTimer?.cancel();
      _shiftTimer = null;
    }
    // Chỉ bật/tắt khi nhu cầu đổi: gọi startAutoRefresh lại sẽ đặt lại hẹn giờ từ đầu,
    // mà trạng thái kênh đổi liên tục lúc mất kết nối (offline -> connecting -> offline).
    final pollTables = poll && _shift.hasOpenShift && _tab == 0;
    if (pollTables != _pollingTables) {
      _pollingTables = pollTables;
      pollTables
          ? _tables.startAutoRefresh(_tablesRefresh)
          : _tables.stopAutoRefresh();
    }
    final pollTakeaway = poll && _shift.hasOpenShift && _tab == 1;
    if (pollTakeaway != _pollingTakeaway) {
      _pollingTakeaway = pollTakeaway;
      pollTakeaway
          ? _takeaway.startAutoRefresh(_tablesRefresh)
          : _takeaway.stopAutoRefresh();
    }
  }

  void _select(int tab) {
    setState(() => _tab = tab);
    _syncTimers();
    if (tab == 0 && _shift.hasOpenShift) _tables.load();
    if (tab == 1) _takeaway.load();
    if (tab == 2 || tab == 4) _loadPerms();
  }

  /// "Xem bill" ở màn Đóng ca: mở đúng tab đang giữ bill chặn đóng ca.
  /// Bàn có món -> Trang chủ; chỉ còn đơn mang đi chưa thu -> Mang đi.
  Future<void> _viewOpenBills() async {
    await Future.wait([_tables.load(), _takeaway.load()]);
    if (!mounted) return;
    final tableBlocking =
        _tables.slots.any((t) => t.billId != null && t.portions > 0);
    final takeawayBlocking =
        _takeaway.orders.any((o) => !o.isPaid && o.portions > 0);
    _select(takeawayBlocking && !tableBlocking ? 1 : 0);
  }

  // ---------------------------------------------------------------- điều hướng sang màn phụ
  Future<void> _push(Widget screen) => Navigator.of(context)
      .push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _openBill(String billId) async {
    await _push(BillScreen(
        repository: _salesRepo,
        billId: billId,
        servingLabel: _shift.servingLabel,
        liveUpdates: _live == null ? null : _billUpdates.stream));
    // Mở bàn / tạo đơn rồi thoát mà chưa gọi món: hủy bill trống để bàn trống lại và
    // không sinh "đơn chưa có món". Server chỉ hủy khi bill thật sự chưa có món.
    try {
      await _salesRepo.discardEmptyBill(billId);
    } catch (e) {
      debugPrint('Fore: không hủy được bill trống $billId: $e');
    }
    if (!mounted) return;
    _tables.load();
    _takeaway.load();
    _shift.loadCloseStatus();
  }

  Future<void> _setPin(String staffId) async {
    final pin = await askPin(context,
        title: 'Mã PIN duyệt',
        subtitle: 'Dùng để duyệt hủy bill đã thu trên máy nhân viên.',
        confirmLabel: 'Lưu PIN');
    if (pin == null || !mounted) return;
    final ok = await guarded(context, () async {
      await _rpc.call('set_staff_pin', {'p_staff': staffId, 'p_pin': pin});
      return true;
    });
    if (ok == true && mounted) showNotice(context, 'Đã lưu mã PIN.');
  }

  Future<void> _openCount(CountKind kind) async {
    await _push(StocktakeScreen(repository: _stockRepo, kind: kind));
    if (mounted) _shift.loadCloseStatus();
  }

  Future<void> _signOut() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final failure = await context.read<SessionController>().signOut();
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(failure.userMessage)));
      return;
    }
    navigator.pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
  }

  // ---------------------------------------------------------------- giao diện
  @override
  Widget build(BuildContext context) {
    final state = context.watch<SessionController>().state;
    final profile = state is SessionSignedIn ? state.profile : null;
    return ListenableBuilder(
      listenable: _shift,
      builder: (context, _) {
        final hasShift = _shift.hasOpenShift;
        final ready = _shift.phase == OpsShiftPhase.ready;
        final tab = hasShift || _tab == 4 ? _tab : 0;
        // Màu icon do theme thanh điều hướng quyết định (chọn / chưa chọn / khóa).
        Widget icon(String asset, bool enabled) => ForeIcon(asset, size: 22);
        return AdaptiveNavScaffold(
          selected: tab,
          onSelect: _select,
          items: [
            AdaptiveNavItem(
                label: 'Trang chủ', icon: icon(ForeIcons.home, true)),
            AdaptiveNavItem(
                label: 'Mang đi',
                icon: icon(ForeIcons.bag, hasShift),
                enabled: hasShift),
            AdaptiveNavItem(
                label: 'Kho',
                icon: icon(ForeIcons.package, hasShift),
                enabled: hasShift),
            AdaptiveNavItem(
                label: 'Đóng ca',
                icon: icon(ForeIcons.lock, hasShift),
                enabled: hasShift),
            AdaptiveNavItem(label: 'Thêm', icon: icon(ForeIcons.plus, true)),
          ],
          body: Column(
            children: [
              ForeHeader(
                shopName: _shift.shop?.name ??
                    (profile?.shopName.isNotEmpty == true
                        ? profile!.shopName
                        : _shift.shopName),
                subtitle: profile == null
                    ? ''
                    : '${_roleLabel(profile)} · ${profile.fullName}',
                onBack: widget.onBackToManagement,
                onChooseShop: () => showShopSwitcher(context),
                pill: ready
                    ? ShiftPill(
                        label: hasShift
                            ? 'Ca của ${_shift.shift!.openedByName}, mở lúc ${formatHm(_shift.shift!.openedAt)}'
                            : 'Chưa mở ca',
                        active: hasShift,
                      )
                    : null,
              ),
              Expanded(child: _content(tab, profile)),
            ],
          ),
        );
      },
    );
  }

  String _roleLabel(Profile profile) => profile.role == StaffRole.owner
      ? 'Chủ quán'
      : (_perms?.jobRole.label ?? 'Nhân viên');

  Widget _content(int tab, Profile? profile) {
    if (_shift.phase == OpsShiftPhase.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_shift.phase == OpsShiftPhase.error) {
      final failure = _shift.failure;
      if (failure != null && failure.isSessionProblem) {
        return EmptyState(
          icon: ForeIcons.lock,
          title: 'Cần đăng nhập lại',
          message: failure.userMessage,
          actionLabel: 'Đăng xuất',
          onAction: _signOut,
        );
      }
      var diagnostic = '';
      if (failure is DatabaseFailure) {
        diagnostic = '\n\nMã lỗi: ${failure.code}';
      } else if (kDebugMode && failure is UnknownFailure) {
        diagnostic = '\n\nChi tiết kỹ thuật: ${failure.detail}';
      }
      return ErrorRetry(
          message:
              '${failure?.userMessage ?? 'Không tải được trạng thái ca.'}$diagnostic',
          onRetry: _shift.load);
    }
    final more = MoreView(
      personName: profile?.fullName ?? '',
      roleLabel: profile == null ? 'Nhân viên' : _roleLabel(profile),
      shopName: _shift.shop?.name ??
          (profile?.shopName.isNotEmpty == true
              ? profile!.shopName
              : _shift.shopName),
      hasOpenShift: _shift.hasOpenShift,
      isOwner: profile?.role.isOwner ?? false,
      permissions: _perms,
      onWaste: () => _push(WasteScreen(repository: _inventoryRepo)),
      onCash: () => _push(CashScreen(repository: _inventoryRepo)),
      onPaidBills: () => _push(PaidBillsScreen(repository: _salesRepo)),
      onSetPin: profile != null && profile.role.isOwner
          ? () => _setPin(profile.staffId)
          : null,
      onSwitchShop: () => showShopSwitcher(context),
      onInbox: () => Navigator.of(context).pushNamed(AppRoutes.inbox),
      onTeam: () => Navigator.of(context).pushNamed(AppRoutes.team),
      onSignOut: _signOut,
    );
    if (!_shift.hasOpenShift) {
      return tab == 4
          ? more
          : NoShiftView(
              shift: _shift,
              onCountOpening: () => _openCount(CountKind.open),
            );
    }
    return switch (tab) {
      0 => TablesView(
          tables: _tables,
          servingLabel: _shift.servingLabel,
          onOpenBill: _openBill),
      1 => TakeawayView(
          takeaway: _takeaway,
          servingLabel: _shift.servingLabel,
          onOpenBill: _openBill),
      2 => StaffKhoHome(
          shift: _shift,
          onCount: _openCount,
          canRecord: _perms?.can('inventory.record') ?? true),
      3 => CloseShiftView(
          shift: _shift,
          onViewBills: _viewOpenBills,
        ),
      _ => more,
    };
  }
}
