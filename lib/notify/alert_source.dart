/// 告警事件源抽象（照抄 dsh-go `notify/chat_alerts.dart` 的 AlertSource /
/// DshAlertSource / outcomeFromEvents），便于纯 Dart 测试用 Fake 驱动。
library;

import 'package:dsh_client/dsh_client.dart'
    show
        ApprovalRequest,
        AssistantMessageEvent,
        DshClient,
        HostEvent,
        SessionLogEvent,
        SessionSummary,
        ToolCallEvent,
        ToolCallPart,
        TurnEndedEvent,
        TurnEndReason,
        TurnStartedEvent;

import 'alert_model.dart' show AlertKind;
import 'alert_text.dart' show kindOfReason, textOfReason;

/// `$events` → 告警的源。抽象出来是为了测试（FakeAlertSource）。
abstract class AlertSource {
  Stream<HostEvent> get events;

  /// 当前代次仍 pending 的请求（重连去重用）。
  List<HostEvent> get pendingRequests;

  bool get connected;

  Future<List<SessionSummary>> listSessions();

  /// 会话最后一轮怎么结束的；读不到返回 null。
  Future<TurnOutcome?> lastTurn(String sessionId);

  /// 审批请求对应的精确 tool call；找不到返回 null。
  Future<ToolCallPart?> approvalCall(ApprovalRequest request);
}

/// 基于 DshClient 的实现。协议层与 dsh-go 同源，API 可直接用。
class DshAlertSource implements AlertSource {
  DshAlertSource(this.client);

  final DshClient client;

  @override
  Stream<HostEvent> get events => client.hostEvents;

  @override
  List<HostEvent> get pendingRequests => client.mux.pendingRequests;

  @override
  bool get connected => client.mux.generation != null;

  @override
  Future<List<SessionSummary>> listSessions() => client.listSessions();

  @override
  Future<ToolCallPart?> approvalCall(ApprovalRequest request) async {
    if (request.callId == null) return null;
    final projections = await client.projections(request.sessionId);
    if (projections == null || projections.asOfSeq < 0) return null;
    final page = await client.history(
      request.sessionId,
      throughSeq: projections.asOfSeq,
      maxMessages: 4,
    );
    for (final event in page.events.reversed) {
      if (event is ToolCallEvent && event.callId == request.callId) {
        return ToolCallPart(id: event.callId, name: event.name, arguments: event.arguments);
      }
      if (event is AssistantMessageEvent) {
        for (final part in event.message.toolCalls) {
          if (part.id == request.callId) return part;
        }
      }
    }
    return null;
  }

  @override
  Future<TurnOutcome?> lastTurn(String sessionId) async {
    final projections = await client.projections(sessionId);
    if (projections == null || projections.asOfSeq < 0) return null;
    final page = await client.history(
      sessionId,
      throughSeq: projections.asOfSeq,
      maxMessages: 1,
    );
    return outcomeFromEvents(page.events, title: projections.title);
  }
}

/// 一轮结束的结果（seq 用于跨重连去重）。
class TurnOutcome {
  const TurnOutcome({
    required this.seq,
    required this.reason,
    this.reply,
    this.title,
  });

  final int seq;
  final TurnEndReason reason;
  final String? reply;
  final String? title;

  AlertKind get kind => kindOfReason(reason);

  String get text => textOfReason(reason, reply);
}

/// [events] 里最后一个 turn/end 及其前面的回复（照抄 dsh-go outcomeFromEvents）。
TurnOutcome? outcomeFromEvents(List<SessionLogEvent> events, {String? title}) {
  TurnEndedEvent? end;
  String? reply;
  for (final event in events) {
    switch (event) {
      case TurnEndedEvent():
        end = event;
      case AssistantMessageEvent(:final message)
          when message.text.trim().isNotEmpty:
        reply = message.text;
      case TurnStartedEvent():
        end = null;
        reply = null;
      default:
        break;
    }
  }
  if (end == null) return null;
  return TurnOutcome(seq: end.seq, reason: end.reason, reply: reply, title: title);
}
