/// 抽屉拖动手势识别器（**照抄 dsh-Go**）。
///
/// # 来源
///
/// 直接移植自 dsh-Go（本机只读副本）：
/// `dsh-go-client 项目的 app/lib/ui/shell/drawer_drag.dart`
/// （该文件与旧 dsh-remote 的同名文件逐字节相同；其自身又是 PiPilot
/// <https://github.com/CikeSeven/pi_pilot> 的 MIT 移植，见 dsh-Go 的
/// `THIRD_PARTY_NOTICES.md`）。两边同为 Flutter，故**逐字保留**类文档、时序铁律、
/// `_slop = 8.0` / `_verticalSlop = kTouchSlop` 两个阈值与 `handleEvent` 的判定顺序。
///
/// # 相对 dsh-Go 的改动（只有三处，都写在下面）
///
/// 1. **触发区**：dsh-Go 把识别器挂在**整列聊天区**上（它没有 40% 条带的诉求）；
///    本工程保留用户 0.1.2 起的「左侧 40% 屏宽」触发区，因此新增
///    [DrawerDragRecognizer.openZoneWidth]：手指落下时水平位置超出该宽度就
///    **完全不参与竞技场**（[addAllowedPointer] 直接返回，连 pointer 都不接管），
///    右侧 60% 的聊天区与改造前一样没有任何 Flutter 手势插手。
///    抽屉打开时（[isOpen] 为真）不做这个限制 —— 打开态由浮层自己那张识别器接
///    「左滑推回」，那个方向不该再按条带限制。
/// 2. **`_slop` 的注释**重写成本工程的语境：抢的不是 `PageView`，而是
///    `WebView`（`AndroidView` / `_PlatformViewGestureRecognizer`）。竞技场机制
///    完全一样：谁先 `resolve(accepted)` 谁拿走这根 pointer，`PlatformView` 被
///    拒后 `rejectGesture` 会把已下发的手指取消。所以「横向先于竖向表态」的
///    8dp 阈值在这里同样是**能不能让 WebView 正常上下滚**的关键。
/// 3. 去掉了 dsh-Go 的 `QuickPanelDragRecognizer`（右侧快捷入口面板本工程没有）。
///
/// # 为什么必须自己判方向（而不是调 `drawerEdgeDragWidth`）
///
/// `Scaffold.drawer` 的拖动区是**一层覆盖在 body 之上的命中带**：横向 drag
/// 识别器一旦参与竞技场并先表态，落在同一点位的 `WebView` 纵向滚动就一起被吞；
/// 而中途放宽/收窄这条带子，只能影响之后新建的识别器，救不了已经在飞的手指。
/// 详见 dsh-Go 原文 `drawer_drag.dart:18-20` 与调研文档 §B。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 抽屉拖动手势识别器：**同一根手指全程由抽屉持有，右滑拉开、左滑推回**。
///
/// 竞技场（gesture arena）的胜负在手势**开始阶段**就决出，事后补救不成立
/// （见文件头）。所以正确做法是从一开始就参与竞争，按方向自己决定去留：
///
/// - 抽屉关着：横向位移超过 slop 后看方向。**向左立刻 reject**，把手势留给
///   聊天区里真正需要横滑的东西（代码块、表格）；**向右才 accept** 开始拉开。
/// - 抽屉已开：左右两个方向都由它持有，于是同一根手指反向左滑时进度连续从
///   1 降到 0（推进回）。
/// - 竖向为主的位移一律 reject，交给聊天列表或抽屉内部的会话列表滚动。
///
/// 时序上有一条铁律：**任何方向判定都必须等位移真正发生之后**，绝不能在
/// pointer 落下瞬间表态。竞技场里谁先 `resolve(accepted)`，其余成员全部收到
/// `rejectGesture` —— 抽屉开着时若在 down 事件就宣布胜利，抽屉里 `InkWell` 的
/// `TapGestureRecognizer` 会当场被拒，点击会话失灵；抽屉内列表的竖向滚动也一样
/// 被杀。`Scrollable` 之所以能和 `Tap` 共存，靠的就是 drag 识别器耐心等过 slop、
/// 让 Tap 在松手时先赢。本识别器遵守同一时序：松手前手指没动过，就什么都不
/// 声明，点击完整放行。
class DrawerDragRecognizer extends OneSequenceGestureRecognizer {
  DrawerDragRecognizer({
    required this.isOpen,
    required this.onStart,
    required this.onDelta,
    required this.onEnd,
    this.openZoneWidth = double.infinity,
    super.debugOwner,
  });

  /// 抽屉当前是否已经打开（哪怕只开了一部分）。
  ///
  /// 已开时不再做方向筛选：两个方向都归抽屉，否则左滑关到一半又往右推
  /// 就会被聊天区里的横滑组件夺走手势。
  final ValueGetter<bool> isOpen;

  final VoidCallback onStart;

  /// 横向位移增量（像素，向右为正）。
  final ValueChanged<double> onDelta;

  /// 手势结束：带横向速度（像素/秒，向右为正），用来决定落到全开还是全关。
  final ValueChanged<double> onEnd;

  /// 「左滑拉抽屉」的触发区宽度（本工程独有的 40% 屏宽条带）。
  ///
  /// 手指按下的水平位置（相对本识别器所在盒子，也就是全屏，所以等同全局坐标）
  /// 超出这个宽度时，本识别器**根本不加入竞技场**：右侧聊天区保持零 Flutter
  /// 横向手势，与 `Scaffold.drawerEdgeDragWidth` 时代的「40% 更左侧」一致。
  ///
  /// 抽屉打开态的识别器传 [double.infinity]（推回不受条带限制）。
  ///
  /// 可变：识别器在 `RawGestureDetector` 里跨帧复用，屏幕旋转后要就地更新
  /// （见 `app_shell.dart` 的 initializer）。
  double openZoneWidth;

  /// 判定横向意图前要累计的位移。
  ///
  /// **必须小于 `kTouchSlop`（18px）**。[WebView] 的平台视图识别器到
  /// `kTouchSlop` 就会向竞技场宣布胜利，谁先表态谁拿走这根 pointer。
  /// 用 `kPanSlop`（36px）的话，真机上手指每帧只挪 5~20px，走到 18px 时
  /// 手势已经归平台视图，永远等不到 36px。
  ///
  /// 取 8px（= 8dp）：既赶在平台视图之前表态，又足以过滤指尖落下时的抖动。
  /// 提前宣布是安全的 —— 聊天区向右滑本来也没有别的组件要。
  static const double _slop = 8.0;

  /// 竖向让位的阈值。列表滚动用的是系统 touch slop，比横向判定宽松一点，
  /// 确保「想滚列表」不会被误判成开抽屉。
  static const double _verticalSlop = kTouchSlop;

  Offset _accum = Offset.zero;
  bool _accepted = false;
  VelocityTracker? _velocity;

  @override
  String get debugDescription => 'drawer drag';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    // 抽屉关着时只在左侧 40%（[openZoneWidth]）起手：右侧聊天区不参与竞技场，
    // 平台视图独占这根手指，纵向与横向滚动都不受任何影响。
    if (!isOpen() && event.localPosition.dx > openZoneWidth) return;
    _accum = Offset.zero;
    _accepted = false;
    _velocity = VelocityTracker.withKind(event.kind);
    startTrackingPointer(event.pointer, event.transform);
    // 抽屉开着也**不能**在这里表态：立刻 accept 会让竞技场当场拒掉同一点位上
    // 的 TapGestureRecognizer，抽屉里的会话项就点不动了（见类文档）。方向判定
    // 一律推迟到第一个 PointerMoveEvent，松手前没位移的点击完整放行。
  }

  @override
  void handleEvent(PointerEvent event) {
    _velocity?.addPosition(event.timeStamp, event.localPosition);

    if (event is PointerMoveEvent) {
      if (_accepted) {
        onDelta(event.delta.dx);
        return;
      }
      _accum += event.delta;
      // 竖向为主：这是在滚聊天列表（或抽屉内的会话列表），让给它。
      if (_accum.dy.abs() > _verticalSlop && _accum.dy.abs() > _accum.dx.abs()) {
        resolve(GestureDisposition.rejected);
        stopTrackingPointer(event.pointer);
        return;
      }
      if (_accum.dx.abs() < _slop) return;
      // 横向意图成立。抽屉已开时左右都归抽屉（右继续拉开、左推回），
      // 关着时只认向右 —— 向左那是聊天区里横滑组件的地盘。
      final bool open = isOpen();
      final double towards = _accum.dx;
      if (open || towards > 0) {
        _accepted = true;
        onStart();
        resolve(GestureDisposition.accepted);
        // slop 期间攒下的位移不能丢，否则抽屉起手会「跳一下」才跟上手指。
        onDelta(_accum.dx);
      } else {
        resolve(GestureDisposition.rejected);
        stopTrackingPointer(event.pointer);
      }
      return;
    }

    if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_accepted) {
        onEnd(endVelocity(event));
      }
      stopTrackingPointer(event.pointer);
      _accepted = false;
    }
  }

  /// 竞技场判我们赢（可能是别人退出后默认胜出）。
  ///
  /// **不能在这里兼职「开始跟手」**。微小位移或单纯点击时，横向意图还没
  /// 判定出来，平台视图那边也因为不够 slop 而放弃 —— 竞技场于是把胜利
  /// 默认判给唯一剩下的我们；在这里开始跟手的话，轻轻一点屏幕、松手后抽屉
  /// 就会自己弹开。
  ///
  /// 所以只认 [handleEvent] 里真正判定过向右意图（或抽屉已开）那一条路径；
  /// 被动获胜一律不做事。
  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {
    stopTrackingPointer(pointer);
    _accepted = false;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  /// 手势结束（[PointerUpEvent] 或 [PointerCancelEvent]）时交给 [onEnd] 的速度。
  @protected
  double endVelocity(PointerEvent event) =>
      _velocity?.getVelocity().pixelsPerSecond.dx ?? 0;
}
