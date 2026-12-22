/// 远程主机二级页（预览站 `app_17k07zen7eg` 为 ground truth）。
///
/// ## 结构（自上而下）
///
/// ```text
/// ‹                                   ← 页头 60 高，只有返回键
/// 远程主机                             ← 大标题 24/600
/// 在手机上连接电脑或服务器上的 DSH        ← 副标题 12 灰
///
/// ┌───────────────────────────────┐
/// │ [06_remote_host] 正在使用「X」  │   ← 「正在使用」卡：图标槽 40 / 图标 26
/// │                  ● 已连接·状态正常│
/// └───────────────────────────────┘
/// DSH 主机                            ← 段标题 13 灰
/// ┌───────────────────────────────┐   ← **一张卡、无分隔线**
/// │ [host] 名称        已连接 [edit]│   ← 行高 68，状态与编辑图标垂直居中
/// │        URL                      │
/// │ [host] 名称        未连接 [edit]│
/// │        URL                      │
/// │ [+ 添加 DSH 主机]               │   ← 同一张卡的最后一行
/// └───────────────────────────────┘
/// 启动                                ← 段标题
/// ┌───────────────────────────────┐
/// │ 连接上次使用的主机         [开关]│
/// └───────────────────────────────┘
/// ```
///
/// ## 行为保留（用户要求「行为保留，只是重排布局」）
///
/// | 行为 | 入口 | 说明 |
/// | --- | --- | --- |
/// | 激活主机 | 点整行 | `activeHostProvider.activate()` → pop |
/// | 编辑 | 行尾 [SettingsIcons.edit] 按钮 | push `HostFormPage(host:)` |
/// | 长按菜单 | 长按整行 | 原底部菜单（编辑 / 设为默认 / 删除）一字未改 |
/// | 设为默认 | 长按菜单 | `HostRepository.setDefault` |
/// | 删除 | 长按菜单 | 二次确认后 `HostRepository.delete` |
/// | 添加主机 | 「添加 DSH 主机」行 | push `HostFormPage()`（新建） |
/// | 连接上次使用的主机 | 「启动」分组开关 | `connectLastHostProvider` |
///
/// 与预览站的差别只有一处：行内多了一个「默认」小药丸（`isDefault` 那台），
/// 预览站没有这个概念但它是既有行为，只能保留（否则用户看不出默认主机是哪台）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../host/host_profile.dart';
import '../../host/host_providers.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/dsh_bottom_sheet.dart' show DshSheetAction, showDshBottomSheet;
import '../widgets/settings_home.dart';
import '../widgets/settings_icons.dart';
import 'connect_last_host.dart';
import 'host_form_page.dart';
import 'host_style.dart';
import 'host_widgets.dart';

/// F5：删除主机确认弹层的文案。
const String kHostDeleteTitle = '删除主机';
const String kHostDeleteCancelLabel = '取消';
const String kHostDeleteConfirmLabel = '删除';

/// 远程主机管理页。
class HostsPage extends ConsumerWidget {
  const HostsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hosts = ref.watch(hostsProvider);
    final active = ref.watch(activeHostProvider);

    return Scaffold(
      backgroundColor: SettingsHomeColors.of(context).background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const HostPageHeader(),
            // 大标题 + 副标题**不依赖主机列表读数**：读盘期间也立即可见
            // （旧版 `SettingsScaffold` 就是这样，避免首帧空白）。
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: HostPageMetrics.pagePaddingX),
              child: HostPageTitle(),
            ),
            Expanded(
              child: hosts.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(HostPageMetrics.pagePaddingX),
                    child: Text(
                      '读取主机列表失败：$error',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeXs,
                        color: SettingsHomeColors.of(context).textSecondary,
                      ),
                    ),
                  ),
                ),
                data: (list) => ListView(
                  padding: const EdgeInsets.fromLTRB(
                    HostPageMetrics.pagePaddingX,
                    0,
                    HostPageMetrics.pagePaddingX,
                    HostPageMetrics.pagePaddingBottom,
                  ),
                  children: [
                    if (active != null || list.isNotEmpty)
                      _CurrentHostCard(active: active ?? list.first, connected: active != null),
                    const HostSectionLabel('DSH 主机', topGap: 24),
                    _HostGroup(
                      hosts: list,
                      active: active,
                      onAdd: () => _openForm(context),
                    ),
                    const HostSectionLabel('启动', topGap: 24),
                    const _LaunchGroup(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openForm(BuildContext context) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const HostFormPage()));
  }
}

/// 页头：左返回 44×44，高度 60（`.topbar{height:60px}`）。
class HostPageHeader extends StatelessWidget {
  const HostPageHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SizedBox(
      height: HostPageMetrics.topBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: HostPageMetrics.pagePaddingX),
        child: Row(
          children: [
            SizedBox(
              width: SettingsHomeMetrics.topBarHeight,
              height: SettingsHomeMetrics.topBarHeight,
              child: InkWell(
                key: const ValueKey<String>('hosts-back'),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                onTap: () => Navigator.of(context).maybePop(),
                child: Semantics(
                  button: true,
                  label: '返回',
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 大标题 + 副标题（`.page-title` 24/600 + `.page-sub` 12 灰）。
class HostPageTitle extends StatelessWidget {
  const HostPageTitle({
    super.key,
    this.title = '远程主机',
    this.subtitle = '在手机上连接电脑或服务器上的 DSH',
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: HostPageMetrics.titleTopGap),
            child: Text(
              title,
              style: TextStyle(
                fontSize: HostPageMetrics.titleSize,
                fontWeight: DswTokens.weightSemiBold,
                letterSpacing: HostPageMetrics.titleLetterSpacing,
                color: colors.textPrimary,
                height: 1.2,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              top: HostPageMetrics.titleBottomGap,
              bottom: HostPageMetrics.subtitleBottomGap,
            ),
            child: Text(
              subtitle,
              style: TextStyle(
                fontSize: HostPageMetrics.subtitleSize,
                fontWeight: DswTokens.weightRegular,
                color: colors.textSecondary,
                height: HostPageMetrics.subtitleLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 段标题（`.section-label{font-size:13px;margin:24px 0 8px 4px}`）。
class HostSectionLabel extends StatelessWidget {
  const HostSectionLabel(this.label, {super.key, this.topGap = 24});

  final String label;
  final double topGap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: topGap,
        bottom: SettingsHomeMetrics.sectionLabelGap,
        left: DswTokens.space4,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: DswTokens.fontSizeXs,
          fontWeight: DswTokens.weightRegular,
          color: colors.textSecondary,
          height: 1,
        ),
      ),
    );
  }
}

/// 「正在使用」卡：图标槽 40 + 标题 15/600 + 状态行（圆点 + 12 灰字）。
class _CurrentHostCard extends StatelessWidget {
  const _CurrentHostCard({required this.active, required this.connected});

  final HostProfile active;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SettingsGroupCard(
      dividerInset: HostPageMetrics.currentPaddingX,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: HostPageMetrics.currentPaddingX,
            vertical: HostPageMetrics.currentPaddingY,
          ),
          child: Row(
            children: [
              SizedBox(
                width: HostPageMetrics.currentIconSlot,
                height: HostPageMetrics.currentIconSlot,
                child: Center(
                  child: SettingsIcon(
                    SettingsIcons.remoteHost,
                    size: HostPageMetrics.currentIconSize,
                    color: colors.rowIcon,
                  ),
                ),
              ),
              const SizedBox(width: HostPageMetrics.currentGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '正在使用「${active.name}」',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: HostPageMetrics.currentTitleSize,
                        fontWeight: DswTokens.weightSemiBold,
                        color: colors.textPrimary,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: HostPageMetrics.currentSubGap),
                    HostStatusLine(
                      connected: connected,
                      text: connected ? '已连接 · 状态正常' : '未连接',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「DSH 主机」分组：**一张卡、无分隔线**，行 + 最后一行「添加 DSH 主机」。
///
/// 预览站这里刻意没有 `.row + .row::before` 分隔线（与关于页不同），所以卡片
/// 用一个裸 [Container] 而不是 [SettingsGroupCard]（后者会自动插分隔线）。
class _HostGroup extends StatelessWidget {
  const _HostGroup({required this.hosts, required this.active, required this.onAdd});

  final List<HostProfile> hosts;
  final HostProfile? active;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.cardFill,
        borderRadius: BorderRadius.circular(SettingsHomeMetrics.cardRadius),
        border: Border.all(
          color: colors.cardStroke,
          width: SettingsHomeMetrics.cardBorderWidth,
        ),
      ),
      child: Column(
        children: [
          for (final host in hosts)
            _HostRow(host: host, active: host.id == active?.id),
          _AddHostRow(onTap: onAdd),
        ],
      ),
    );
  }
}

/// 一行主机：图标 22 + 名称 / URL + 右侧状态 + 编辑按钮（状态与编辑图标
/// **都垂直居中**）。
class _HostRow extends ConsumerWidget {
  const _HostRow({required this.host, required this.active});

  final HostProfile host;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = SettingsHomeColors.of(context);
    return SettingsPressable(
      onTap: () async {
        await ref.read(activeHostProvider.notifier).activate(host);
        if (context.mounted) Navigator.of(context).pop();
      },
      // 长按仍弹原来的「编辑 / 设为默认 / 删除」菜单（行为保留）。
      onLongPress: () => _showActions(context, ref),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: HostPageMetrics.hostRowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: HostPageMetrics.currentPaddingX),
          child: Row(
            children: [
              SizedBox(
                width: HostPageMetrics.hostIconSize,
                height: HostPageMetrics.hostIconSize,
                child: SettingsIcon(
                  SettingsIcons.remoteHost,
                  size: HostPageMetrics.hostIconSize,
                  color: colors.rowIcon,
                ),
              ),
              const SizedBox(width: HostPageMetrics.rowGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            host.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: HostPageMetrics.hostNameSize,
                              fontWeight: DswTokens.weightRegular,
                              color: colors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (host.isDefault) ...[
                          const SizedBox(width: DswTokens.space8),
                          const _DefaultBadge(),
                        ],
                      ],
                    ),
                    const SizedBox(height: HostPageMetrics.hostUrlGap),
                    Text(
                      host.baseUri.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: HostPageMetrics.hostUrlSize,
                        fontWeight: DswTokens.weightRegular,
                        color: colors.textSecondary,
                        height: 1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: HostPageMetrics.rowGap),
              HostStatusLine(connected: active),
              const SizedBox(width: HostPageMetrics.editGap),
              _EditButton(host: host),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    final t = context.dsw;
    final repository = await ref.read(hostRepositoryProvider.future);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DswTokens.pagePadding,
                DswTokens.space16,
                DswTokens.pagePadding,
                DswTokens.space8,
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  host.name,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeS,
                    fontWeight: DswTokens.weightSemiBold,
                    color: t.textPrimary,
                  ),
                ),
              ),
            ),
            _SheetAction(
              icon: DswIcons.edit,
              label: '编辑',
              onTap: () {
                Navigator.of(sheetContext).pop();
                Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => HostFormPage(host: host)),
                );
              },
            ),
            _SheetAction(
              icon: DswIcons.check,
              label: '设为默认',
              onTap: () async {
                Navigator.of(sheetContext).pop();
                await repository.setDefault(host.id);
                ref.invalidate(hostsProvider);
              },
            ),
            _SheetAction(
              icon: DswIcons.delete,
              label: '删除',
              danger: true,
              onTap: () async {
                Navigator.of(sheetContext).pop();
                // F5：破坏性确认也统一到同一个底部弹层（设计语言 §9 默认黑字不用红）。
                final confirmed = await showDshBottomSheet(
                  context,
                  title: kHostDeleteTitle,
                  description: '确定删除「${host.name}」？该主机的令牌也会一并清除。',
                  barrierLabel: '关闭$kHostDeleteTitle确认',
                  actions: const [
                    DshSheetAction(label: kHostDeleteCancelLabel, value: false),
                    DshSheetAction(label: kHostDeleteConfirmLabel, value: true, isConfirm: true),
                  ],
                );
                if (confirmed != true) return;
                await repository.delete(host.id);
                ref.invalidate(hostsProvider);
              },
            ),
            const SizedBox(height: DswTokens.space8),
          ],
        ),
      ),
    );
  }
}

/// 行尾编辑按钮：24×24 槽 + 15 号图标 + 0.55 不透明度（`.host-edit`）。
///
/// 点它 → **现有的编辑表单**（与长按菜单里的「编辑」同一条路径）。
class _EditButton extends StatelessWidget {
  const _EditButton({required this.host});

  final HostProfile host;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SizedBox(
      width: HostPageMetrics.editButtonSize,
      height: HostPageMetrics.editButtonSize,
      child: InkWell(
        key: ValueKey<String>('host-edit-${host.id}'),
        borderRadius: BorderRadius.circular(DswTokens.radiusSm),
        overlayColor: WidgetStatePropertyAll(colors.pressed),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => HostFormPage(host: host)),
        ),
        child: Semantics(
          button: true,
          label: '编辑 ${host.name}',
          child: Center(
            child: SettingsIcon(
              SettingsIcons.edit,
              size: HostPageMetrics.editIconSize,
              color: HostPageMetrics.editIconColor(colors),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「添加 DSH 主机」行（`.add{min-height:56px}`，图标 17 + 16 号字）。
class _AddHostRow extends StatelessWidget {
  const _AddHostRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SettingsPressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: HostPageMetrics.addRowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: HostPageMetrics.currentPaddingX),
          child: Row(
            children: [
              SizedBox(
                width: HostPageMetrics.addIconSize,
                height: HostPageMetrics.addIconSize,
                child: SettingsIcon(
                  SettingsIcons.plus,
                  size: HostPageMetrics.addIconSize,
                  color: colors.rowIcon,
                ),
              ),
              const SizedBox(width: HostPageMetrics.rowGap),
              Expanded(
                child: Text(
                  '添加 DSH 主机',
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeM,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                    height: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「启动」分组：「连接上次使用的主机」开关。
class _LaunchGroup extends ConsumerWidget {
  const _LaunchGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = SettingsHomeColors.of(context);
    final enabled = ref.watch(connectLastHostProvider);
    return SettingsGroupCard(
      dividerInset: HostPageMetrics.currentPaddingX,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: HostPageMetrics.switchRowHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: HostPageMetrics.currentPaddingX),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '连接上次使用的主机',
                    style: TextStyle(
                      fontSize: DswTokens.fontSizeM,
                      fontWeight: DswTokens.weightRegular,
                      color: colors.textPrimary,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(width: HostPageMetrics.rowGap),
                HostSwitch(
                  key: const ValueKey<String>('host-connect-last'),
                  value: enabled,
                  onChanged: (v) => ref.read(connectLastHostProvider.notifier).set(v),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 「默认」小药丸（既有行为，预览站没有：保留以便用户认出默认主机）。
class _DefaultBadge extends StatelessWidget {
  const _DefaultBadge();

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: DswTokens.space8, vertical: DswTokens.space2),
      decoration: BoxDecoration(
        color: t.bgMarkdownTag,
        borderRadius: BorderRadius.circular(DswTokens.radiusFull),
      ),
      child: Text(
        '默认',
        style: TextStyle(fontSize: DswTokens.fontSizeXxxs, color: t.textSecondary),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({required this.icon, required this.label, required this.onTap, this.danger = false});

  final DswIconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final color = danger ? t.error : t.textPrimary;
    return ListTile(
      leading: DswIcon(icon, size: 18, color: color),
      title: Text(label, style: TextStyle(fontSize: DswTokens.fontSizeS, color: color)),
      onTap: onTap,
    );
  }
}
