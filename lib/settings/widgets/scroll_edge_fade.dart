/// 滚动到边的柔化：只有当边缘**还有内容可滚**时，那一侧才渐隐；静止时不压暗。
///
/// 照抄 dsh-Go `app/lib/ui/common/scroll_edge_fade.dart`（同一套
/// `NotificationListener<ScrollNotification>` + `ShaderMask(dstIn)` 结构），
/// 只留 R 设置页用得上的**底边**：顶边由吸顶顶栏自己的渐变羽化负责，
/// 叠两层反而会在大标题区压出一条暗带。
library;

import 'package:material_ui/material_ui.dart';

/// 底边渐隐的滚动容器。
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({super.key, required this.child, this.top = false, this.bottom = true});

  final Widget child;

  /// 是否柔化顶边（设置页用 false，见文件头）。
  final bool top;

  /// 是否柔化底边。
  final bool bottom;

  /// 有这么多内容在边缘之外时，那一侧完全渐隐（dsh-Go `extent`）。
  static const double extent = 12;

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  double _top = 0;
  double _bottom = 0;

  bool _onScroll(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final top = widget.top ? metrics.extentBefore.clamp(0.0, ScrollEdgeFade.extent) : 0.0;
    final bottom = widget.bottom ? metrics.extentAfter.clamp(0.0, ScrollEdgeFade.extent) : 0.0;
    if (top != _top || bottom != _bottom) {
      setState(() {
        _top = top;
        _bottom = bottom;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (n) => _onScroll(n.metrics, n.depth),
    child: NotificationListener<ScrollNotification>(
      onNotification: (n) => _onScroll(n.metrics, n.depth),
      // 一直在树上：边缘变化时孩子的状态不丢。
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final h = rect.height <= 0 ? 1.0 : rect.height;
          return LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _top > 0 ? const Color(0x00000000) : const Color(0xFF000000),
              const Color(0xFF000000),
              const Color(0xFF000000),
              _bottom > 0 ? const Color(0x00000000) : const Color(0xFF000000),
            ],
            stops: [0, (_top / h).clamp(0.0, 0.5), 1 - (_bottom / h).clamp(0.0, 0.5), 1],
          ).createShader(rect);
        },
        child: widget.child,
      ),
    ),
  );
}
