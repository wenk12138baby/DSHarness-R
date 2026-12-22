/// iOS 式右滑转场 —— 结构照抄 dsh-Go
/// `app/lib/ui/theme/page_transitions.dart` 的 `AppPageTransitionsBuilder`，
/// 去掉 R 端暂时用不到的部分（卡片展开 `CardOrigin`、快照 `SnapshotWidget`、
/// 弹簧落位），只保留「推入 + 下层退让 + 手势返回」三件事。
///
/// 行为（与 dsh-Go 一致）：
///
/// - 新页从右侧滑入，左边缘带一道渐变阴影（`_PushIn`）；
/// - 下层页面左移 1/4 屏宽并轻微变暗（`_Recede`），深色下变暗更多；
/// - 从屏幕左缘 20dp 的条带内横滑可跟手返回，过半或甩出即退出，
///   否则回弹（`_BackGesture`）。Android 14+ 的系统预测返回手势走框架的
///   `PredictiveBackRoute` 钩子，同一个 builder 也吃得到。
///
/// 时长 / 缓动取 [AppMotion]（数值照抄 dsh-Go `motion.dart`）。
library;

import 'package:flutter/gestures.dart' show HorizontalDragGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';

/// 全平台统一用 [AppPageTransitionsBuilder]（Android 也走 iOS 式右滑）。
///
/// 挂在 `MaterialApp.theme` / `darkTheme` 的 `pageTransitionsTheme` 上（`lib/main.dart`）。
const PageTransitionsTheme kDswPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: AppPageTransitionsBuilder(),
    TargetPlatform.iOS: AppPageTransitionsBuilder(),
    TargetPlatform.macOS: AppPageTransitionsBuilder(),
    TargetPlatform.windows: AppPageTransitionsBuilder(),
    TargetPlatform.linux: AppPageTransitionsBuilder(),
    TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
  },
);

/// 二级页推入 / 推出的转场 builder。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Duration get transitionDuration => AppMotion.push;

  @override
  Duration get reverseTransitionDuration => AppMotion.push;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 手势进行中时线性跟手，否则走 glide（与 dsh-Go 的 `linear` 开关同义）。
    final bool linear = route.popGestureInProgress;
    return _BackGesture(
      route: route,
      child: _Recede(
        animation: secondaryAnimation,
        linear: linear,
        child: _PushIn(animation: animation, linear: linear, child: child),
      ),
    );
  }
}

/// 进场页：从右侧滑入，左缘一道渐变阴影。
class _PushIn extends StatefulWidget {
  const _PushIn({required this.animation, required this.linear, required this.child});

  final Animation<double> animation;
  final bool linear;
  final Widget child;

  @override
  State<_PushIn> createState() => _PushInState();
}

class _PushInState extends State<_PushIn> {
  late CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _curved = _curve();
  }

  CurvedAnimation _curve() => CurvedAnimation(
    parent: widget.animation,
    curve: widget.linear ? Curves.linear : AppMotion.glide,
    reverseCurve: widget.linear ? Curves.linear : AppMotion.glide.flipped,
  );

  @override
  void didUpdateWidget(_PushIn old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation || old.linear != widget.linear) {
      _curved.dispose();
      _curved = _curve();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final position = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(_curved);
    return SlideTransition(
      position: position,
      textDirection: Directionality.of(context),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          widget.child,
          PositionedDirectional(
            start: -14,
            width: 14,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _curved,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: dark ? 0.22 : 0.06),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 下层页：左移 1/4 屏宽 + 轻微变暗。
class _Recede extends StatefulWidget {
  const _Recede({required this.animation, required this.linear, required this.child});

  final Animation<double> animation;
  final bool linear;
  final Widget child;

  @override
  State<_Recede> createState() => _RecedeState();
}

class _RecedeState extends State<_Recede> {
  late CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _curved = _curve();
  }

  CurvedAnimation _curve() => CurvedAnimation(
    parent: widget.animation,
    curve: widget.linear ? Curves.linear : AppMotion.glide,
    reverseCurve: widget.linear ? Curves.linear : AppMotion.glide.flipped,
  );

  @override
  void didUpdateWidget(_Recede old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation || old.linear != widget.linear) {
      _curved.dispose();
      _curved = _curve();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return SlideTransition(
      position: Tween<Offset>(begin: Offset.zero, end: const Offset(-0.25, 0)).animate(_curved),
      textDirection: Directionality.of(context),
      transformHitTests: false,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: _curved,
                child: ColoredBox(color: Colors.black.withValues(alpha: dark ? 0.32 : 0.10)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 返回手势：左缘 20dp 条带内横滑跟手；Android 预测返回走框架钩子。
class _BackGesture extends StatefulWidget {
  const _BackGesture({required this.route, required this.child});

  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture> with SingleTickerProviderStateMixin {
  /// 左缘可触发区宽度（与 dsh-Go 的 `_edge` 一致）。
  static const double _edge = 20;

  /// 甩出判定（屏宽 / 秒，与 dsh-Go 的 `_minFlingVelocity` 一致）。
  static const double _minFlingVelocity = 1;

  late final AnimationController _settle = AnimationController(vsync: this, duration: AppMotion.push);
  HorizontalDragGestureRecognizer? _drag;

  /// 手势进行中的路由进度（1 = 完全显示）。
  double? _progress;

  /// 松手后的落点方向，供 [_settle] 结束时提交。
  bool _leaving = false;

  PageRoute<dynamic> get _route => widget.route;

  bool get _canGesture => _route.isCurrent && _route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      if (_route.isCurrent) _route.handleUpdateBackGestureProgress(progress: _settle.value);
    });
  }

  @override
  void dispose() {
    _drag?.dispose();
    _settle.dispose();
    super.dispose();
  }

  double get _width => context.size?.width ?? MediaQuery.sizeOf(context).width;

  double _sign() => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _onPointerDown(PointerDownEvent event) {
    if (!_canGesture || _settle.isAnimating) return;
    (_drag ??= HorizontalDragGestureRecognizer(debugOwner: this)
          ..onStart = _onStart
          ..onUpdate = _onUpdate
          ..onEnd = _onEnd
          ..onCancel = _onCancel)
        .addPointer(event);
  }

  void _onStart(DragStartDetails details) {
    if (!_canGesture) return;
    _progress = 1;
    _route.handleStartBackGesture(progress: 1);
  }

  void _onUpdate(DragUpdateDetails details) {
    final progress = _progress;
    if (progress == null) return;
    final next = (progress - _sign() * details.primaryDelta! / _width).clamp(0.0, 1.0);
    _progress = next;
    _route.handleUpdateBackGestureProgress(progress: next);
  }

  void _onEnd(DragEndDetails details) {
    final progress = _progress;
    if (progress == null) return;
    final velocity = _sign() * details.velocity.pixelsPerSecond.dx / _width;
    final leave = velocity.abs() >= _minFlingVelocity ? velocity > 0 : progress < 0.5;
    _finish(from: progress, leave: leave);
  }

  void _onCancel() {
    final progress = _progress;
    if (progress != null) _finish(from: progress, leave: false);
  }

  void _finish({required double from, required bool leave}) {
    final target = leave ? 0.0 : 1.0;
    _leaving = leave;
    _settle.value = from;
    if (from == target) {
      _done();
      return;
    }
    _settle
        .animateTo(target, duration: AppMotion.push, curve: AppMotion.glide)
        .whenCompleteOrCancel(_done);
  }

  void _done() {
    _progress = null;
    if (!mounted) return;
    if (_leaving) {
      _route.handleCommitBackGesture();
    } else {
      _route.handleCancelBackGesture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    final edge = _edge + (Directionality.of(context) == TextDirection.rtl ? inset.right : inset.left);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        PositionedDirectional(
          start: 0,
          width: edge,
          top: 0,
          bottom: 0,
          child: Listener(onPointerDown: _onPointerDown, behavior: HitTestBehavior.translucent),
        ),
      ],
    );
  }
}
