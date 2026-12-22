/// 告警文案纯函数（照抄 dsh-go `notify/chat_alerts.dart` 的无 Flutter 依赖段）。
///
/// DS Harness R 暂无 l10n，中文文案以常量形式放本文件底部；以后接 l10n 时
/// 只需把常量换成查表，函数签名不动。
library;

import 'package:dsh_client/dsh_client.dart'
    show ApprovalRequest, ToolCallPart, TurnEndReason, UserQuestion;

import 'alert_model.dart' show AlertKind;

const String kUntitledSession = '未命名对话';
const String kTurnDone = '这一轮已完成';
const String kOutputLimit = '已结束 · 达到单次输出长度上限';
const String kStopped = '已停下';
const String kTurnBlocked = '这一轮被拦截了';
const String kEngineRestarted = '已中断 · 引擎重启过';
const String kMissingKey = '出错了 · 还没有配置密钥';
const String kTurnFailed = '这一轮出错了';
const String kQuestion = '问你一个问题';

const String kRunCommand = '运行命令';
const String kWriteFile = '写入文件';
const String kEditFile = '修改文件';
const String kOpenPage = '打开网页';
const String kWebSearch = '联网搜索';

/// 密钥打码：保留前 8 位，其余以 • 代替（照 dsh-go secret_mask 的意图）。
String _masked(String text) {
  // sk-xxx / Bearer xxx / key=value 三类密钥：保留前缀与前 8 位，其余打码。
  final RegExp pattern = RegExp(
    r'(sk-|Bearer\s+|(?:token|access_token|api_key|apikey|secret|password)\s*[=:]\s*)'
    r'([A-Za-z0-9._~+/=\-]{8,})',
    caseSensitive: false,
  );
  return text.replaceAllMapped(pattern, (Match m) {
    final String prefix = m.group(1) ?? '';
    final String value = m.group(2) ?? '';
    return '$prefix${value.substring(0, 8)}••••••';
  }).replaceAll(RegExp('•{6,}'), '••••••');
}

/// 会话标题：脱敏、压缩连续圆点、空则「未命名对话」。
String alertTitle(String? title) {
  final String? t = title == null ? null : _masked(title).trim();
  return t == null || t.isEmpty ? kUntitledSession : t;
}

/// [max] 字以内的一行正文：去 markdown、压空白、先打码再截断（避免泄露尾部）。
String? snippet(String? text, {int max = 120}) {
  if (text == null) return null;
  final String flat = _masked(text)
      .replaceAll(RegExp(r'```[a-zA-Z0-9_-]*'), ' ')
      .replaceAll(RegExp(r'^\s{0,3}(#{1,6}|>|[-*+]|\d+\.)\s+', multiLine: true), '')
      .replaceAll(RegExp(r'\*\*|__|`'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (flat.isEmpty) return null;
  final List<int> chars = flat.runes.toList();
  if (chars.length <= max) return flat;
  return '${String.fromCharCodes(chars.take(max)).trimRight()}…';
}

/// 一轮结束的原因 → 告警种类（照 dsh-go chat_alerts.dart:151-155）。
AlertKind kindOfReason(TurnEndReason reason) => switch (reason.kind) {
      'completed' || 'max-tokens' => AlertKind.done,
      'aborted' => AlertKind.stopped,
      _ => AlertKind.failed,
    };

/// 一轮结束的正文：优先用模型原始报错的**文案表**，绝不把原始报错直接弹出。
String textOfReason(TurnEndReason reason, String? reply) {
  switch (reason.kind) {
    case 'completed':
      final String? s = snippet(reply);
      return s == null ? kTurnDone : '已完成 · $s';
    case 'max-tokens':
      return kOutputLimit;
    case 'aborted':
      return kStopped;
    case 'blocked':
      return kTurnBlocked;
    case 'interrupted':
      return kEngineRestarted;
    default:
      final String? code = reason.error?.code;
      if (code == 'MISSING_CREDENTIAL') return kMissingKey;
      final String? detail = _failureDetail(code);
      if (detail == null) return kTurnFailed;
      return '出错了 · $detail';
  }
}


/// 常见错误码 → 短文案（照 dsh-go turn_failure_text 的意图，未覆盖的返回 null）。
String? _failureDetail(String? code) => switch (code) {
      'AUTH' => '鉴权失败',
      'QUOTA' || 'ACCOUNT_QUOTA' => '额度不足',
      'RATE_LIMIT' => '请求过于频繁',
      'CONTEXT_WINDOW_EXCEEDED' => '上下文超长',
      'SERVER' || 'HTTP_5XX' || 'TIMEOUT' || 'TRANSPORT' => '服务暂时不可用',
      'EMPTY_RESPONSE' => '没有收到回复',
      _ => null,
    };

/// 审批正文：动词按工具名取，补 displayReason（中文优先），截断 90 字。
String approvalText(ApprovalRequest request) {
  final String action = switch (request.toolName) {
    'bash' || 'pwsh' => kRunCommand,
    'write' => kWriteFile,
    'edit' || 'str_replace_editor' => kEditFile,
    'web_fetch' => kOpenPage,
    'web_search' => kWebSearch,
    final String name => '使用工具 $name',
  };
  final String raw = request.displayReason['zh-CN'] ??
      request.displayReason['zh-Hans'] ??
      request.displayReason['zh'] ??
      request.displayReason['en'] ??
      request.reason ??
      '';
  final String? reason = snippet(raw, max: 90);
  if (reason == null) return '等你确认：$action';
  return '等你确认：$action · $reason';
}

/// 审批的精确预览（拿到 tool call 且完全一致时才有按钮）。
/// 返回正文与展开态；读不到返回 null（通知只留「打开对话」）。
({String text, String fullText})? approvalPreview(
  ApprovalRequest request,
  ToolCallPart? call,
) {
  if (call == null || request.callId != call.id || request.toolName != call.name) return null;
  final Map<String, Object?>? args = call.decodedArguments;
  if (args == null) return null;
  final String label;
  final Object? raw;
  switch (call.name) {
    case 'bash':
    case 'pwsh':
      label = '运行';
      raw = args['command'];
    case 'write':
      label = '写入';
      raw = args['file_path'] ?? args['path'];
    case 'edit':
    case 'str_replace_editor':
      label = '修改';
      raw = args['file_path'] ?? args['path'];
    case 'web_fetch':
      label = '打开';
      raw = args['url'];
    default:
      return null; // 其它工具拿不到可靠预览 → 不给按钮
  }
  if (raw is! String || raw.trim().isEmpty) return null;
  final String first = raw.trim().split('\n').first;
  final String paragraph = raw.trim().split(RegExp(r'\n\s*\n')).first;
  return (
    text: snippet('$label：$first', max: 89)!,
    fullText: snippet('$label：$paragraph', max: 4096)!,
  );
}

/// 提问正文：首问截断 90 字，多问带数量。
String questionText(UserQuestion question) {
  final String raw = question.question;
  final String? first = snippet(raw, max: 90);
  if (first == null) return kQuestion;
  return '问你：$first';
}

/// 多个问题时带数量（调用方传 count）。
String questionsText(String first, int count) =>
    '问你：$first（共 $count 个）';
