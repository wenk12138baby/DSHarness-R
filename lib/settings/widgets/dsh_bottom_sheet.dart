/// 全 App 复用的**底部弹层**（设计语言 §7.6 + 账号二级页预览站 `.sheet`）。
///
/// 规格（预览站 CSS 原文 → Flutter）：
///
/// | 项 | 值 | 来源 |
/// | --- | --- | --- |
/// | 遮罩 | `rgba(0,0,0,.28)` | `.sheet-mask` |
/// | 面板 | 白底、圆角 20 **仅上边**、从底部升起、极轻投影 | `.sheet-panel` |
/// | 抓手条 | 36×4、`#E0E1E5`、居中、下间距 [DshSheetMetrics.gripBottomGap] | `.sheet-grip` |
/// | 标题 | 16/600 | `.sheet-title` |
/// | 说明 | 12–13 灰 | `.sheet-url` / `.sheet-note` |
/// | 按钮 | [DshSheetMetrics.buttonHeight] 高、圆角 10、两按钮等宽并排、间距 12、次按钮白底 + 1px `#E3E4E8` 描边 + 黑字 | `.sheet-close` / §7.5 |
///
/// ## V5（用户 2026-11-29 决策）：整体放大 25%
///
/// 真机上弹层偏小、按钮不好按，用户要求整体放大 25%。落地方式：
///
/// - 按钮高 **46 → 56**（用户直接点名）；
/// - 标题 / 说明 / 按钮三处**垂直间距各 +4**；
/// - 抓手条的下间距 **14 → 20**；
/// - 面板内边距同比放大 25%（16 → 20、12 → 15、24 → 30）。
///
/// **所有数值集中在 [DshSheetMetrics] 一处**，改口径只改这一个类（测试也断言它）。
///
/// ## 为什么不用 `showModalBottomSheet`
///
/// `showModalBottomSheet` 自带拖拽把手、`Material` 背景色和 M3 的圆角/阴影，
/// 要一一抵消反而更绕；这里用 [showGeneralDialog] + 自己画面板，尺寸与颜色
/// 完全可控，且能拿到「点了哪个按钮」的 `bool` 结果。
///
/// ## 同类确认弹窗统一用它
///
/// 这是本项目**唯一**的确认类弹层入口：以后新增的确认（退出账号、清理缓存、
/// 重连等）一律调用 [showDshBottomSheet]，不要再用 `AlertDialog` 或
/// `showModalBottomSheet`。
///
/// ## F5（0.1.9 真机反馈）：提示也走这里，且**一次只弹一个**
///
/// 用户要求「所有提示统一用底部弹层（退出登录那个风格）：标题 + 说明 +
/// 单按钮『确认』」。于是：
///
/// 1. 提示用 [showDshNoticeSheet]（单按钮「确认」的薄包装，仍然走
///    [showDshBottomSheet]，样式与退出登录完全一致）；
/// 2. 模块级 [_sheetShowing] 守卫保证**同一时刻只可能有一个弹层**：连点两下、
///    或两个异步分支同时报错时，后来者直接忽略（返回 `null`），不会叠两层。
///
/// 守卫是 `dart:async` 无关的普通 bool：`showGeneralDialog` 的 Future 在弹层
/// 关闭后完成，`finally` 里复位；异常路径也复位，不会把整个 App 卡成「永不弹层」。
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_tokens.dart';
import 'settings_home.dart';

/// 底部弹层的**唯一数值来源**（V5：整体放大 25%，全部集中在这里）。
///
/// 改尺寸只改这个类：面板、抓手条、标题、说明、按钮都从这个类取数，
/// 测试也直接断言它（`test/settings/dsh_bottom_sheet_test.dart`）。
abstract final class DshSheetMetrics {
  /// 面板内边距：左右 16 → 20、上 12 → 15、下 24 → 30（V5 同比 ×1.25）。
  static const double panelPaddingX = 20;
  static const double panelPaddingTop = 15;
  static const double panelPaddingBottom = 30;

  /// 抓手条 36×4（§7.6）；下间距 14 → 20（V5）。
  static const double gripWidth = 36;
  static const double gripHeight = 4;
  static const double gripBottomGap = 20;

  /// 标题 16/600（§7.6）。
  static const double titleFontSize = 16;

  /// 说明 13 灰（§7.6）；与标题的间距 8 → 12（V5 +4）。
  static const double descriptionFontSize = 13;
  static const double titleDescriptionGap = 12;

  /// 说明与按钮行的间距 16 → 20（V5 +4）。
  static const double descriptionButtonGap = 20;

  /// 按钮高 46 → 56（V5）；圆角 10、两按钮间距 12（§4 / §7.5 不变）。
  static const double buttonHeight = 56;
  static const double buttonRadius = 10;
  static const double buttonGap = 12;

  /// 按钮文字 15/600（§3）。
  static const double buttonFontSize = 15;
}

/// 底部弹层的按钮文案与行为。
@immutable
class DshSheetAction {
  const DshSheetAction({required this.label, required this.value, this.isConfirm = false});

  /// 按钮文案。
  final String label;

  /// 点击后 `Future` 的返回值。
  final bool value;

  /// 是否是「确认」那一侧（右侧）。样式目前与取消按钮一致（都是次按钮），
  /// 保留这个标记是为了将来需要强调色时有稳定的语义位。
  final bool isConfirm;
}

/// 「提示」类弹层的默认按钮文案（F5：单按钮「确认」）。
const String kDshSheetConfirmLabel = '确认';

/// 当前是否有底部弹层正在显示（F5 单例守卫）。
///
/// 只给测试读：正常业务代码不需要关心它，直接调 [showDshBottomSheet] 即可。
@visibleForTesting
bool get dshBottomSheetShowing => _activeSheetContext?.mounted ?? false;

/// 把单例守卫复位（只给测试用，避免一条用例残留状态污染下一条）。
@visibleForTesting
void resetDshBottomSheetGuard() => _activeSheetContext = null;

/// 全局单例守卫：**正在显示弹层的那个调用方 context**。
///
/// 用 `context.mounted` 判活而不是一个布尔量：布尔量只能靠 Future 完成来复位，
/// 而「弹出后整棵树被销毁（页面被 pop / 宿主被拆）」时那个 Future 不一定完成，
/// 守卫会永久卡在 true —— 之后整个 App 再也弹不出任何提示。
/// context 一旦卸载 `mounted` 自动变 false，守卫自愈。
BuildContext? _activeSheetContext;

/// 弹层里渲染一个按钮时的最终样式（内部用）。
/// 现在两个按钮都是「次按钮」：白底 + 1px 描边 + 黑字，不用红（设计语言 §2）。
class _SheetButton extends StatelessWidget {
  const _SheetButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.colors,
  });

  final String label;
  final VoidCallback onTap;
  final SettingsHomeColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DshSheetMetrics.buttonHeight,
      child: Material(
        color: colors.cardFill,
        borderRadius: BorderRadius.circular(DshSheetMetrics.buttonRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DshSheetMetrics.buttonRadius),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed) ? colors.pressed : Colors.transparent,
          ),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DshSheetMetrics.buttonRadius),
              border: Border.all(color: colors.sheetButtonBorder, width: SettingsHomeMetrics.cardBorderWidth),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: DshSheetMetrics.buttonFontSize, // 15/600（§3 按钮文字 15）
                fontWeight: DswTokens.weightSemiBold,
                color: colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹层面板的实际内容（独立成 Widget，方便测试直接 pump）。
class DshBottomSheetPanel extends StatelessWidget {
  const DshBottomSheetPanel({
    super.key,
    required this.title,
    this.description,
    required this.actions,
    required this.onAction,
  });

  /// 标题（16/600，如「退出主机登录」）。
  final String title;

  /// 说明文字（12–13 灰，可选）。
  final String? description;

  /// 底部按钮（1–2 个；2 个时等宽并排、间距 12）。
  final List<DshSheetAction> actions;

  /// 点击某个按钮的回调（由 `showDshBottomSheet` 负责 `pop`）。
  final ValueChanged<DshSheetAction> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.sheetPanel,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(SettingsHomeMetrics.sheetRadius),
        ),
        // 预览站 `box-shadow:0 -8px 24px rgba(0,0,0,.08)`：层级投影，不是装饰。
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            DshSheetMetrics.panelPaddingX,
            DshSheetMetrics.panelPaddingTop,
            DshSheetMetrics.panelPaddingX,
            DshSheetMetrics.panelPaddingBottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 抓手条：36×4、底色 #E0E1E5、居中、下间距 20（V5：14 → 20）。
              Center(
                child: Container(
                  width: DshSheetMetrics.gripWidth,
                  height: DshSheetMetrics.gripHeight,
                  margin: const EdgeInsets.only(bottom: DshSheetMetrics.gripBottomGap),
                  decoration: BoxDecoration(
                    color: colors.sheetGrip,
                    borderRadius: BorderRadius.circular(DshSheetMetrics.gripHeight / 2),
                  ),
                ),
              ),
              Text(
                title,
                style: TextStyle(
                  fontSize: DshSheetMetrics.titleFontSize,
                  fontWeight: DswTokens.weightSemiBold,
                  color: colors.textPrimary,
                  height: 1.25,
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: DshSheetMetrics.titleDescriptionGap),
                Text(
                  description!,
                  style: TextStyle(
                    fontSize: DshSheetMetrics.descriptionFontSize, // 13 灰
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
              const SizedBox(height: DshSheetMetrics.descriptionButtonGap),
              Row(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: DshSheetMetrics.buttonGap),
                    Expanded(
                      child: _SheetButton(
                        // 稳定的测试锚点（同一弹层里两个按钮的文案可能相同）。
                        key: ValueKey<String>('dsh-sheet-action-${actions[i].label}'),
                        label: actions[i].label,
                        colors: colors,
                        onTap: () => onAction(actions[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 从底部升起一个弹层，返回被点按钮的 [DshSheetAction.value]；
/// 点遮罩 / 系统返回 / 未选择就关闭 → `null`。
///
/// [barrierLabel] 给无障碍读屏用（如「关闭退出主机登录确认」）。
Future<bool?> showDshBottomSheet(
  BuildContext context, {
  required String title,
  String? description,
  required List<DshSheetAction> actions,
  String? barrierLabel,
}) {
  assert(actions.isNotEmpty, '底部弹层至少要有一个按钮');
  assert(actions.length <= 2, '底部弹层最多两个按钮（设计语言 §7.5）');
  // F5 单例守卫：已经有一个弹层在显示时，后来者**直接忽略**（返回 null），
  // 不叠第二层。典型场景：连点两下「通用设置」、两个异步失败同时提示。
  if (_activeSheetContext?.mounted ?? false) return Future<bool?>.value(null);
  _activeSheetContext = context;
  return _showSheet(context, title, description, actions, barrierLabel);
}

Future<bool?> _showSheet(
  BuildContext context,
  String title,
  String? description,
  List<DshSheetAction> actions,
  String? barrierLabel,
) async {
  try {
    return await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: barrierLabel ?? title,
      // 遮罩 rgba(0,0,0,.28)，与预览站 `.sheet-mask` 一致（淡入淡出由路由层处理）。
      barrierColor: SettingsHomeMetrics.sheetMask,
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, animation, secondaryAnimation) => const SizedBox.shrink(),
      transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final Widget panel = DshBottomSheetPanel(
          title: title,
          description: description,
          actions: actions,
          onAction: (action) => Navigator.of(dialogContext).pop(action.value),
        );
        return Align(
          alignment: Alignment.bottomCenter,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: Material(type: MaterialType.transparency, child: panel),
          ),
        );
      },
    );
  } finally {
    // 无论点按钮 / 点遮罩 / 系统返回，路由一关就放开守卫。
    _activeSheetContext = null;
  }
}

/// **提示类**弹层（F5）：标题 + 可选说明 + 单按钮「确认」。
///
/// 这就是「退出登录那个弹层」的单按钮版本 —— 不返回用户选择（提示没有分支），
/// 只保证样式一致、且受单例守卫保护。
Future<void> showDshNoticeSheet(
  BuildContext context, {
  required String title,
  String? description,
  String confirmLabel = kDshSheetConfirmLabel,
  String? barrierLabel,
}) async {
  await showDshBottomSheet(
    context,
    title: title,
    description: description,
    barrierLabel: barrierLabel ?? '关闭$title提示',
    actions: [DshSheetAction(label: confirmLabel, value: true)],
  );
}
