/// 「系统权限」二级页（0.2.0 真实实现）。
///
/// 4 项：系统通知 / 文件授权 / 后台保持连接 / 防后台被杀（省电策略）。
/// 三态显示：绿点=已允许、橙点=未请求、红点=已限制（红点在文字前）。
/// 点击行为：权限项请求 / 后台项开关前台服务 / 省电项跳系统设置。
/// 设计语言与既有设置页一致（SettingsScaffold + SettingsCard + 令牌）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../notify/notify_settings_card.dart' show NotifySettingsCard;
import '../../shell/dsw_context.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/dsh_bottom_sheet.dart'
    show DshSheetAction, showDshBottomSheet, showDshNoticeSheet;
import '../widgets/settings_home.dart'
    show
        SettingsGroupCard,
        SettingsHomeChevron,
        SettingsHomeColors,
        SettingsHomeMetrics;
import '../widgets/settings_ui.dart';
import 'permission_state.dart';

/// 页面标题。
const String kPermissionsPageTitle = '系统权限';

/// 状态文案。
const String kPermGranted = '已允许';
const String kPermDenied = '未请求';
const String kPermNeverAsk = '已限制';
const String kPermUnknown = '不支持';

/// 三态圆点颜色（iOS 风格，深浅色通用）。
const Color kPermDotGreen = Color(0xFF34C759);
const Color kPermDotOrange = Color(0xFFFF9F0A);
const Color kPermDotRed = Color(0xFFFF453A);
const Color kPermDotGray = Color(0xFF8A8A90);

/// 行定义。
const String kPermRowNotification = '系统通知';
const String kPermRowStorage = '文件授权';
const String kPermRowKeepAlive = '后台保持连接';
const String kPermRowBattery = '防后台被杀';

/// 说明文案。
const String kPermStorageSubtitle = '上传文件 / 图片时按需使用系统选择器';
const String kPermBatterySubtitle = '需在系统设置中手动加入省电白名单';
const String kPermKeepAliveSubtitle = '常驻一条静默通知以保持连接';

/// 被永久拒绝后的引导文案。
const String kPermNeverAskTitle = '权限已被系统限制';
const String kPermNeverAskMessage =
    '请在系统设置中手动允许该权限，返回后状态会自动更新。';
const String kPermNeverAskOpenSettings = '去设置';
const String kPermNeverAskCancel = '取消';

/// 「系统权限」页。
class PermissionsPage extends ConsumerStatefulWidget {
  const PermissionsPage({super.key});

  @override
  ConsumerState<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends ConsumerState<PermissionsPage>
    with WidgetsBindingObserver {
  PermissionSnapshot _snapshot = const PermissionSnapshot();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统设置返回时立即刷新状态。
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    // FutureProvider 非 autoDispose 且无依赖源：不 invalidate 会永远返回首次
    // 快照——从系统设置授权返回 / 重进页面都会显示旧状态。
    ref.invalidate(permissionSnapshotProvider);
    final snapshot = await ref.read(permissionSnapshotProvider.future);
    if (!mounted) return;
    setState(() {
      _snapshot = snapshot;
      _loading = false;
    });
  }

  /// 刷新单项（写入本地状态，避免整页 reload 闪烁）。
  void _patch(PermissionSnapshot Function(PermissionSnapshot) update) {
    if (!mounted) return;
    setState(() => _snapshot = update(_snapshot));
  }

  Future<void> _requestPermission(
    String permission,
    PermissionTriState Function(PermissionSnapshot) pick,
    PermissionSnapshot Function(PermissionSnapshot, PermissionTriState) write,
  ) async {
    final bridge = ref.read(permissionBridgeProvider);
    final result = await bridge.request(permission);
    _patch((s) => write(s, result));
    if (result == PermissionTriState.neverAsk && mounted) {
      final ok = await showDshBottomSheet(
        context,
        title: kPermNeverAskTitle,
        description: kPermNeverAskMessage,
        barrierLabel: '关闭$kPermNeverAskTitle确认',
        actions: const [
          DshSheetAction(label: kPermNeverAskCancel, value: false),
          DshSheetAction(label: kPermNeverAskOpenSettings, value: true, isConfirm: true),
        ],
      );
      if (ok == true && mounted) await bridge.openAppSettings();
    }
  }

  Future<void> _toggleKeepAlive() async {
    final bridge = ref.read(permissionBridgeProvider);
    final bool next;
    if (_snapshot.keepAliveRunning) {
      next = !(await bridge.stopKeepAlive());
    } else {
      next = await bridge.startKeepAlive();
    }
    _patch((s) => s.copyWith(keepAliveRunning: next));
    if (!mounted) return;
    await showDshNoticeSheet(
      context,
      title: next ? '后台保持已开启' : '后台保持已关闭',
      description: next ? kPermKeepAliveSubtitle : null,
    );
  }

  Future<void> _openBattery() async {
    await ref.read(permissionBridgeProvider).openBatterySettings();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return SettingsScaffold(
      title: kPermissionsPageTitle,
      showBack: true,
      body: ListView(
        padding: kSettingsBodyPadding,
        children: [
          const SizedBox(height: DswTokens.space4),
          Text(
            '让 App 在后台保持连接、按需使用文件与通知。',
            style: TextStyle(
              fontSize: DswTokens.fontSizeXs,
              color: t.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: DswTokens.space12),
          SettingsGroupCard(
            showDividers: true,
            dividerInset: DswTokens.space12,
            dividerRightInset: DswTokens.space12,
            children: [
              _TriStateRow(
                label: kPermRowNotification,
                state: _snapshot.notification,
                loading: _loading,
                onTap: () => _requestPermission(
                  kPermNotification,
                  (s) => s.notification,
                  (s, v) => s.copyWith(notification: v),
                ),
              ),
              _TriStateRow(
                label: kPermRowStorage,
                subtitle: kPermStorageSubtitle,
                state: _snapshot.storage,
                loading: _loading,
                onTap: () => _requestPermission(
                  kPermStorage,
                  (s) => s.storage,
                  (s, v) => s.copyWith(storage: v),
                ),
              ),
              _BoolRow(
                label: kPermRowKeepAlive,
                subtitle: kPermKeepAliveSubtitle,
                on: _snapshot.keepAliveRunning,
                onTap: _toggleKeepAlive,
              ),
              _BoolRow(
                label: kPermRowBattery,
                subtitle: kPermBatterySubtitle,
                on: _snapshot.batteryIgnored,
                onTap: _openBattery,
              ),
            ],
          ),
          // 0.2.4：通知分类开关（5 类 + 总开关，开启自动启保活）。
          const NotifySettingsCard(),
        ],
      ),
    );
  }
}

/// 状态点 + 文案（点在文字前）。
class _StateDot extends StatelessWidget {
  const _StateDot({required this.state, this.loading = false});

  final PermissionTriState state;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (state) {
      PermissionTriState.granted => kPermDotGreen,
      PermissionTriState.denied => kPermDotOrange,
      PermissionTriState.neverAsk => kPermDotRed,
      PermissionTriState.unknown => kPermDotGray,
    };
    // loading 时状态还没读到，用灰色点 + 空文案（不用转圈动画：权限 check 是
    // 同步级快操作，转圈在测试里还会让 pumpAndSettle 永不收敛）。
    final Color dotColor = loading ? kPermDotGray : color;
    final String label = loading
        ? ''
        : switch (state) {
            PermissionTriState.granted => kPermGranted,
            PermissionTriState.denied => kPermDenied,
            PermissionTriState.neverAsk => kPermNeverAsk,
            PermissionTriState.unknown => kPermUnknown,
          };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: DswTokens.space8),
        Text(
          label,
          style: TextStyle(
            fontSize: DswTokens.fontSizeXs,
            color: color,
            height: 1,
          ),
        ),
      ],
    );
  }
}

/// 三态行（系统通知 / 文件授权）。
class _TriStateRow extends StatelessWidget {
  const _TriStateRow({
    required this.label,
    required this.state,
    required this.onTap,
    this.subtitle,
    this.loading = false,
  });

  final String label;
  final String? subtitle;
  final PermissionTriState state;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DswTokens.space12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeM,
                        fontWeight: DswTokens.weightRegular,
                        color: colors.textPrimary,
                        height: 1,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: DswTokens.fontSizeXs,
                          color: colors.textSecondary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _StateDot(state: state, loading: loading),
              const SizedBox(width: DswTokens.space8),
              SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bool 行（后台保持 / 防后台被杀）。
class _BoolRow extends StatelessWidget {
  const _BoolRow({
    required this.label,
    required this.subtitle,
    required this.on,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: DswTokens.space12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeM,
                        fontWeight: DswTokens.weightRegular,
                        color: colors.textPrimary,
                        height: 1,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: DswTokens.fontSizeXs,
                          color: colors.textSecondary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _StateDot(state: on ? PermissionTriState.granted : PermissionTriState.denied),
              const SizedBox(width: DswTokens.space8),
              SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }
}
