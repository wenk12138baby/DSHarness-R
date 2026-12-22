/// 远程主机页 / 添加主机页共用的两个小组件：状态行与开关。
///
/// 单独成文件是为了让 `hosts_page.dart` 与 `host_form_page.dart` 共用它们
/// **而不互相 import**（两页本来就有 HostFormPage 的引用关系，再反向引用会成环）。
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_tokens.dart';
import '../widgets/settings_home.dart';
import 'host_style.dart';

/// 状态行：6 号圆点 + 12 号灰字，两者垂直居中。
class HostStatusLine extends StatelessWidget {
  const HostStatusLine({super.key, required this.connected, this.text});

  final bool connected;

  /// 文案；为空时已连接显示「已连接」、未连接显示「未连接」。
  final String? text;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: HostPageMetrics.dotSize,
          height: HostPageMetrics.dotSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: connected ? HostPageMetrics.okOf(context) : HostPageMetrics.warnOf(context),
          ),
        ),
        const SizedBox(width: HostPageMetrics.dotGap),
        Text(
          text ?? (connected ? '已连接' : '未连接'),
          style: TextStyle(
            fontSize: HostPageMetrics.statusSize,
            fontWeight: DswTokens.weightRegular,
            color: colors.textSecondary,
            height: 1,
          ),
        ),
      ],
    );
  }
}

/// 预览站样式的开关：48×28、圆角 14、开=强调黑、关=`#E3E4E8`
/// （`.switch` / `.switch.off`），滑块 22 号白圆 + 1px 投影。
class HostSwitch extends StatelessWidget {
  const HostSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final Color track = value
        ? (Theme.of(context).brightness == Brightness.dark ? colors.textPrimary : const Color(0xFF111214))
        : HostPageMetrics.switchOffFill;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          width: HostPageMetrics.switchWidth,
          height: HostPageMetrics.switchHeight,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(HostPageMetrics.switchHeight / 2)),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: HostPageMetrics.switchHeight - 6,
              height: HostPageMetrics.switchHeight - 6,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x2E000000), offset: Offset(0, 1), blurRadius: 2)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

