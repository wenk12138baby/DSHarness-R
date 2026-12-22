/// 侧边栏最底部的账号栏（决策 #7 / F4）。
///
/// 结构：
/// ```
/// AccountBar                          ← 一行
/// ├─ 头像                             ← DswIcons.userOutlineMedium 占位（未登录）
/// ├─ 用户名                            ← 未登录「未登录」
/// └─ 三点（ellipsisOutlineMedium）      ← 点击 = 与整行一样直接进设置
/// ```
///
/// **用户决策 #7 与 F4（0.1.5 真机反馈）**：
/// * 头像用 [DswIcons.userOutlineMedium] 占位（官方 `AccountAvatar.tsx:18` 无头像时同款）；
/// * 右侧三点用 [DswIcons.ellipsisOutlineMedium]（官方 `AccountMenu.tsx:70`），
///   **图标保留**；
/// * **F4**：点三点的行为改成和点整行**完全一致** —— 直接调 [onSettingsTap]
///   进设置页，不再先弹一个只有「设置」一项的菜单（真机上「点开弹窗 → 取消 →
///   再点整行」是多余的两步）。
///
/// 数据：[accountProvider]（`AccountProfile?`）：
/// * `null` / `loggedIn == false` → 未登录：图标占位 + 文案「未登录」；
/// * 已登录：`avatarUrl` 有值 → 网络头像（失败退回图标占位）；
///   否则仍用图标占位；文案 = `displayName`，缺失时「已登录」。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/account_repository.dart';
import '../../api/api_providers.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import 'sidebar_row.dart';

/// 侧边栏底部账号栏。
class AccountBar extends ConsumerWidget {
  const AccountBar({super.key, this.onSettingsTap});

  /// 点整栏（= 进设置）。
  ///
  /// F4：右侧「⋯」用的是同一个回调（不再有独立菜单），因此不需要第二个回调。
  final VoidCallback? onSettingsTap;

  /// 右侧三点按钮的 key（测试用）。
  static const ValueKey<String> moreKey = ValueKey<String>('accountMore');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final account = ref.watch(accountProvider);

    // 加载中 / 出错都当「未登录」渲染：侧栏不该因为账号接口而空掉或报错。
    final profile = account.value;
    final loggedIn = profile?.loggedIn ?? false;
    final name = loggedIn ? (profile?.displayName ?? '已登录') : '未登录';

    return Padding(
      padding: EdgeInsetsDirectional.only(top: DswTokens.space8 * kSidebarScale),
      child: SidebarRow(
        height: kAccountBarHeight,
        semanticLabel: loggedIn ? '账号：$name' : '未登录，点击进入设置',
        onTap: onSettingsTap,
        // P3 窄屏兜底：放大后「头像 + 间距 + ⋯按钮」的最小宽也变大了，
        // 极窄抽屉（< [kAccountMoreButtonMinRowWidth]）放不下时先牺牲右侧
        // ⋯（整行本身仍然可点进设置，行为不变），保住头像与用户名不溢出。
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool showMore = constraints.maxWidth >= kAccountMoreButtonMinRowWidth;
            return Row(
              children: [
                _Avatar(profile: profile, loggedIn: loggedIn, colors: t),
                const SizedBox(width: kAccountNameGap),
                Expanded(
                  child: SidebarRowTitle(name, color: loggedIn ? t.textPrimary : t.textTertiary),
                ),
                if (showMore)
                  Semantics(
                    button: true,
                    label: '账号操作',
                    child: GestureDetector(
                      key: moreKey,
                      behavior: HitTestBehavior.opaque,
                      // F4：三点 = 整行（直接进设置，不弹菜单）。
                      onTap: onSettingsTap,
                      child: SizedBox(
                        width: kAccountMoreButtonSize,
                        height: kAccountMoreButtonSize,
                        child: Center(
                          child: DswIcon(
                            // 官方 `AccountMenu.tsx:70` 的横向省略号。
                            DswIcons.ellipsisOutlineMedium,
                            size: kSidebarIconSize,
                            strokeWidth: DswIcons.strokeMedium,
                            color: t.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 头像：`avatarUrl` 网络图 → [DswIcons.userOutlineMedium] 占位。
class _Avatar extends StatelessWidget {
  const _Avatar({required this.profile, required this.loggedIn, required this.colors});

  final AccountProfile? profile;
  final bool loggedIn;
  final DswTokens colors;

  @override
  Widget build(BuildContext context) {
    final url = profile?.avatarUrl;
    final background = loggedIn ? colors.accentTertiary : colors.bgModulePlatform;
    final foreground = loggedIn ? colors.link : colors.textTertiary;

    final placeholder = DswIcon(
      // 官方 `AccountAvatar.tsx:18`：无头像时用 `IconUserOutlineMedium`。
      DswIcons.userOutlineMedium,
      size: kAccountAvatarIconSize,
      strokeWidth: DswIcons.strokeMedium,
      color: foreground,
    );

    return ClipOval(
      child: SizedBox.square(
        dimension: kAccountAvatarSize,
        child: Container(
          color: background,
          alignment: Alignment.center,
          child: url == null || url.isEmpty
              ? placeholder
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  // 头像加载失败不让侧栏报错：退回图标占位。
                  errorBuilder: (context, error, stackTrace) => Center(child: placeholder),
                ),
        ),
      ),
    );
  }
}
