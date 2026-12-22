/// 从 [HostProfile] 造出可用的 DSH 客户端 / 探测可达性 / 生成 WebView URL。
///
/// 连接流程：先用 [detectGateway] 自动识别主机形态（fnOS 网关 / 原生 dsh web / 无鉴权），
/// 拿到 cookie 后装进 `DshConnection`，再等 mux 就绪。用户只需填地址 + 令牌，
/// 不需要知道自己属于哪种形态。
library;

import 'dart:async';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart' as dsh_client;

import 'gateway_detector.dart';
import 'host_profile.dart';
import 'host_repository.dart';

/// 连接一台主机失败（DNS、拒绝连接、TLS、令牌被拒、mux 未就绪……）。
///
/// [cause] 保留原始异常，调用方可据 `DshHttpException.statusCode` 等再细分。
class DshHostUnavailableException implements Exception {
  const DshHostUnavailableException(this.host, this.message, {this.cause});

  final HostProfile host;
  final String message;
  final Object? cause;

  @override
  String toString() =>
      'DshHostUnavailableException(${host.baseUri}): $message${cause == null ? '' : ' ($cause)'}';
}

class ConnectionFactory {
  ConnectionFactory({
    required HostRepository hosts,
    this.readyTimeout = const Duration(seconds: 20),
  }) {
    _hosts = hosts;
  }

  late final HostRepository _hosts;

  /// 等第一个 `ready` 代的超时。
  final Duration readyTimeout;

  /// 用 host 配置构造**已登录**且 mux 已就绪的客户端。
  ///
  /// 调用方负责 `client.close()`。
  ///
  /// 识别结果会通过 [onDetected] 回调（调用方据此把 `gatewayKind` 持久化到 HostProfile，
  /// 下次可跳过探测直走对应分支；识别失败时也会回调，kind 为 unknown）。
  Future<dsh_client.DshClient> connect(
    HostProfile host, {
    Duration? timeout,
    void Function(GatewayKind kind)? onDetected,
  }) async {
    final deadline = timeout ?? readyTimeout;
    final token = await _hosts.tokenFor(host.id);
    final httpClient = _httpClientFor(host);

    // ── 自动识别形态（用户无感）────────────────────────────────────────
    final detection = await detectGateway(host: host, token: token, httpClient: httpClient);
    onDetected?.call(detection.kind);
    // 识别结果持久化：下次可直走对应分支。失败（unknown）也写，让下次重新探测。
    if (host.gatewayKind != detection.kind.wire) {
      await _hosts.setGatewayKind(host.id, detection.kind.wire);
    }
    final cookieHeader = detection.cookieHeader;
    final error = detection.error;
    if (error != null || (cookieHeader == null && detection.kind != GatewayKind.noAuth)) {
      httpClient.close(force: true);
      throw DshHostUnavailableException(host, error ?? '无法连接主机');
    }

    final connection = dsh_client.DshConnection(host.baseUri, httpClient: httpClient);
    if (cookieHeader != null) applyCookieHeader(connection, cookieHeader);
    final client = _ManagedDshClient(connection, ownedHttpClient: httpClient);
    try {
      await client.mux.ready(timeout: deadline);
      return client;
    } on Object catch (error) {
      await client.close();
      throw DshHostUnavailableException(host, _messageFor(error), cause: error);
    }
  }

  /// 轻量探测：只做形态识别，不建 mux。
  ///
  /// 返回 null 表示可以连；否则返回用户可读的失败原因。
  ///
  /// [token] 用于「表单里刚填、还没保存」的场景：新建主机时令牌尚未写入
  /// secure storage，只按 host.id 去读会读到 null，导致探测误报「主机需要令牌」。
  Future<String?> probe(
    HostProfile host, {
    String? token,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final effectiveToken = token?.trim().isNotEmpty == true ? token!.trim() : await _hosts.tokenFor(host.id);
    final httpClient = _httpClientFor(host);
    try {
      final r = await detectGateway(host: host, token: effectiveToken, httpClient: httpClient, timeout: timeout);
      return r.error;
    } finally {
      httpClient.close(force: true);
    }
  }

  /// 生成 WebView 要加载的 URL。
  ///
  /// 按形态决定：
  /// - fnOS 网关：`{base}/__access?access_token=X`（网关 302 种 cookie → 再 302 到 `/?token=` 让
  ///   DSH 自己登录，全部在 WebView 内自动完成，不需要 App 手里有 launch token）
  /// - 原生 dsh web：`{base}/?token=X`
  /// - 无鉴权 / 没令牌：`{base}/`
  ///
  /// [kind] 为 null 时取 [HostProfile.gatewayKind]；仍为 unknown 时退回 `/?token=`
  /// （原生形态的老行为）。
  Uri webUrlFor(HostProfile host, {String? token, GatewayKind? kind}) {
    final trimmed = token?.trim();
    final base = host.baseUri;
    if (trimmed == null || trimmed.isEmpty) return base;
    final effective = kind ?? GatewayKind.fromWire(host.gatewayKind);
    return switch (effective) {
      GatewayKind.fnosGateway => base.replace(
          path: '${base.path}$kFnosAccessEntry',
          queryParameters: {'access_token': trimmed},
        ),
      GatewayKind.noAuth => base,
      GatewayKind.nativeDsh || GatewayKind.unknown => base.replace(path: '${base.path}/', queryParameters: {'token': trimmed}),
    };
  }

  /// [webUrlFor] 的异步版：自动从 [HostRepository] 取该主机的令牌。
  ///
  /// **必须重新读一次仓库里的 profile**：调用方手里那份 `HostProfile` 可能是
  /// `activate()` 时的旧快照（`gatewayKind` 还是 unknown），直接拿它拼 URL 会
  /// 把 fnOS 用户送进不带令牌的裸地址 → 网关 403（用户实测的那个报错）。
  Future<Uri> webUrlForHost(HostProfile host) async {
    final latest = _hosts.byId(host.id) ?? host;
    return webUrlFor(latest, token: await _hosts.tokenFor(latest.id));
  }

  HttpClient _httpClientFor(HostProfile host) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    if (host.allowSelfSigned && host.baseUri.scheme == 'https') {
      // 仅对用户显式勾选「允许自签名」的 HTTPS 主机生效。
      client.badCertificateCallback = (cert, hostName, port) => true;
    }
    return client;
  }

  String _messageFor(Object error) {
    if (error is dsh_client.DshHttpException) {
      if (error.isUnauthorized) return '令牌无效或已过期，请重新填写';
      if (error.isForbidden) return '主机拒绝了本次请求（Host/Origin 校验未通过）';
      return '主机返回 HTTP ${error.statusCode}';
    }
    if (error is dsh_client.DshTransportException) return '无法连接主机：${error.message}';
    if (error is dsh_client.DshProtocolException) return '主机响应无法解析：${error.message}';
    if (error is dsh_client.DshCarrierLostException) return '连接中断：${error.message}';
    if (error is dsh_client.DshCarrierRefusedException) return '主机拒绝连接：${error.message}';
    if (error is TimeoutException) return '连接超时';
    if (error is SocketException) return '网络错误：${error.message}';
    if (error is HandshakeException) return 'TLS 握手失败：${error.message}';
    return '连接失败：$error';
  }
}

/// 自带 `HttpClient` 时必须由自己关（[dsh_client.DshConnection] 只关它自己
/// new 出来的那个）；否则每次重连都会漏一个连接池。
class _ManagedDshClient extends dsh_client.DshClient {
  _ManagedDshClient(super.connection, {this.ownedHttpClient});

  final HttpClient? ownedHttpClient;

  @override
  Future<void> close() async {
    await super.close();
    ownedHttpClient?.close(force: true);
  }
}
