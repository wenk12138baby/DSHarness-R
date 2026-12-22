/// 测试用最小 `DshCarrier`：完全内存，可控地应答 unary RPC 与逻辑流。
///
/// 为什么自己写：`packages/dsh_client/test/support/fake_dsh.dart` 里的
/// `FakeDsh` 是 **test 目录内的私有文件**，没有从 `package:dsh_client` 导出，
/// 跨包 import 不到；本文件只依赖 `package:dsh_client/dsh_client.dart` 的公开
/// 类型（[DshCarrier]、[DshMuxLink]、[RpcOk]、[RpcError]），是「复用公开类型」
/// 而不是复制 harness 实现。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';

/// 一条 `open` 请求。[openStream] 由测试按需推帧。
class FakeStream {
  FakeStream(this.endpoint, this.args);

  final String endpoint;
  final Map<String, Object?> args;
  final List<Object?> sent = [];
  final Set<String> cancelledFor = {};

  /// 下行一帧。
  void item(Object? value) => _link?._send(itemFrame(value));

  /// 下行 error 帧。
  void error(String code, String message) =>
      _link?._send({'type': 'error', 'streamId': _id!, 'error': {'code': code, 'message': message, 'details': {}}});

  /// 下行 end 帧。
  void end() => _link?._send({'type': 'end', 'streamId': _id!});

  FakeLink? _link;
  String? _id;

  Map<String, Object?> itemFrame(Object? value) => {'type': 'item', 'streamId': _id!, 'value': value};
}

/// 逻辑流句柄（测试侧）。
typedef FakeStreamHandler = void Function(FakeStream stream);

class FakeCarrier implements DshCarrier {
  FakeCarrier({
    this.onCall,
    this.onOpen,
    this.hostVersionValue,
    this.allowsAll = true,
    this.refusedEndpoints = const {},
  });

  /// `endpoint` + `args` → `{ok: true, value}` 或 `{ok: false, error: {...}}`。
  /// 抛异常表示 carrier 层失败。
  final FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args)? onCall;

  /// 每个 `open` 的回调；不处理时流保持静默。
  final FakeStreamHandler? onOpen;

  final String? hostVersionValue;

  /// 假 carrier 能不能读 Host 页面（Tier A/B）。
  final bool allowsAll;
  final Set<String> refusedEndpoints;

  final List<FakeStream> streams = [];
  final List<Map<String, Object?>> calls = [];

  /// 当前链路（`close()` 之后为 null）。
  FakeLink? link;
  bool closed = false;

  /// 手动触发一次链路丢失（自动重连由 DshMux 处理）。
  void dropLink() => link?.lose();

  @override
  String get kind => 'fake';

  @override
  String? get hostVersion => hostVersionValue;

  @override
  DshTracer? get tracer => null;

  @override
  bool get supportsUplink => true;

  @override
  bool allowsEndpoint(String endpoint) => allowsAll && !refusedEndpoints.contains(endpoint);

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    calls.add({'endpoint': endpoint, 'args': args});
    final handler = onCall;
    if (handler == null) {
      return RpcError(DshRemoteException('gateway/not-found', 'no handler for $endpoint'));
    }
    final result = await handler(endpoint, args);
    if (result['ok'] == true) return RpcOk(result['value']);
    return RpcError(DshRemoteException.fromJson(result['error']));
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) async {
    if (closed) throw const DshCarrierLostException('carrier closed');
    final created = FakeLink(this);
    link = created;
    return created;
  }

  @override
  Future<void> close() async {
    closed = true;
    await link?.close(1000, 'carrier closed');
  }
}

class FakeLink implements DshMuxLink {
  FakeLink(this._carrier);

  final FakeCarrier _carrier;
  DshMuxFrameHandler? _onFrame;
  DshMuxLossHandler? _onLost;
  bool _lost = false;
  bool _closed = false;

  String? _eventsId;

  @override
  void start({required DshMuxFrameHandler onFrame, required DshMuxLossHandler onLost}) {
    _onFrame = onFrame;
    _onLost = onLost;
  }

  @override
  void open(String streamId, String endpoint, Map<String, Object?> payload) {
    final args = (payload['args'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
    if (endpoint == r'$events') {
      _eventsId = streamId;
      // 每个新代立刻 ready，模拟 Host 的 `$events` 握手。
      scheduleMicrotask(() {
        if (_lost || _closed) return;
        _send({
          'type': 'item',
          'streamId': streamId,
          'value': {
            'type': 'ready',
            'clientId': 'client-1',
            'host': {'home': '/home/user'},
          },
        });
      });
      return;
    }
    final stream = FakeStream(endpoint, args)
      .._link = this
      .._id = streamId;
    _carrier.streams.add(stream);
    scheduleMicrotask(() {
      if (_lost || _closed) return;
      _carrier.onOpen?.call(stream);
    });
  }

  void _send(Map<String, Object?> frame) {
    if (_lost || _closed) return;
    scheduleMicrotask(() => _onFrame?.call(frame));
  }

  /// 测试侧往 `$events` 推一条事件。
  void event(Object? value) {
    final id = _eventsId;
    if (id == null) return;
    _send({'type': 'item', 'streamId': id, 'value': value});
  }

  void lose() {
    if (_lost) return;
    _lost = true;
    _onLost?.call(const DshCarrierLostException('fake link lost'), null);
  }

  @override
  void sendItem(String streamId, Object? value) {}

  @override
  void endUplink(String streamId) {}

  @override
  void cancel(String streamId) {
    for (final s in _carrier.streams) {
      if (s._id == streamId) s.cancelledFor.add(streamId);
    }
  }

  @override
  Future<void> close(int code, String reason) async {
    _closed = true;
  }
}
