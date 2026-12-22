/// 告警模型：哪些 DSH 事件值得「看一眼」，与怎么展示（系统通知 / 应用内横幅）无关。
///
/// 照抄 dsh-go `app/lib/notify/chat_alerts.dart` 的 [AlertKind] / [ChatAlert]，
/// 删掉宠物层字段（petText/petToken/choices）与手机操控分支——DS Harness R
/// 没有宠物气泡，也没有手机操控。
library;

/// 五类告警，顺序与设置页开关一致。
enum AlertKind {
  /// 一轮正常结束（或撞输出上限）。
  done,

  /// 一轮失败（模型错误 / 引擎重启 / 被拦截）。
  failed,

  /// 一轮被用户停下。
  stopped,

  /// 有工具调用等审批。
  approval,

  /// ask_user_question 等回答。
  question;

  /// 等用户处理：走高优先级通知通道。
  bool get attention => this == approval || this == question;

  /// 锁屏文案：不含任何会话内容（会话标题含项目名/路径，上锁屏是隐私事故）。
  String get publicText => switch (this) {
        done => '有一轮完成了',
        failed => '有一轮出错了',
        stopped => '有一轮停下了',
        approval => '有一步等你确认',
        question => '有个问题等你回答',
      };
}

/// 一条值得告诉用户的事。
class ChatAlert {
  const ChatAlert({
    required this.hostId,
    required this.sessionId,
    required this.kind,
    required this.key,
    required this.title,
    required this.text,
    this.eventId,
    this.canApprove = false,
    this.fullText,
    this.turnEndKind,
    this.reply,
  });

  /// 主机 id（对应 HostProfile.id，用于通知分组与点击回跳）。
  final String hostId;

  /// 要打开的顶层会话（子代理的请求已归根）。
  final String sessionId;

  final AlertKind kind;

  /// 会话内身份：`turn`（新轮覆盖旧轮）或请求的 eventId。
  final String key;

  /// 会话标题（已脱敏/截断，无标题为「未命名对话」）。
  final String title;

  /// 一行正文（"已完成 · 回复开头" / "等你确认：运行命令"）。
  final String text;

  final String? eventId;

  /// 精确知道是哪次工具调用时，通知上才有「拒绝 / 允许本次」按钮。
  final bool canApprove;

  /// 展开态正文（审批命令首段）；null 时用 [text]。
  final String? fullText;

  /// turn/end 的线上 reason 原值，让信号处理不依赖 UI 文案。
  final String? turnEndKind;

  /// 完成类的一行回复摘要。
  final String? reply;

  @override
  String toString() => 'ChatAlert(${kind.name} $sessionId "$title" / "$text")';
}

/// 会话内轮次结束告警的固定 key：新一轮覆盖上一轮。
const String turnKey = 'turn';
