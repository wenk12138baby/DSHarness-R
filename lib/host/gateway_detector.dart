/// 自动识别主机形态：用同一枚令牌依次尝试，哪条路通就用哪条，用户无感。
///
/// 三种形态（用户不需要知道自己属于哪种）：
///
/// 1. **fnOS 网关**（本 fpk 的 `gateway/server.mjs`）
///    - 第 1 层门禁：`GET /__access?access_token=X` → 302 + `Set-Cookie: dsh-access=X`
///      之后每个请求都要带 `dsh-access` cookie，否则 403（`renderAccessDenied`）
///    - 第 2 层 DSH：网关对没 dsh cookie 的请求 302 到 `/?token=<launch>`，
///      DSH 回 303 + `Set-Cookie: dsh-auth-*`（浏览器无感，App 要自己跟一跳）
///
/// 2. **原生 dsh web**（PC 上 `dsh web` 直起）
///    - `GET /?token=X` → 303 + `Set-Cookie: dsh-auth-*`（X 是 launch token）
///
/// 3. **无鉴权**（本地调试 / 反代已鉴权）
///    - 不带令牌 `GET /` → 200
///
/// 探测顺序：fnOS → 原生 → 无鉴权。先试 fnOS 是因为 `/__access` 在原生 dsh web 上是 404，
/// 一次就能回退；反过来先试 `?token=` 在 fnOS 上会被门禁 403，也能回退但多一跳。
///
/// 识别结果只用于两件事：① 让 `DshConnection` 拿到正确的 Cookie 头；
/// ② 让 WebView 知道该用 `/__access?access_token=` 还是 `/?token=` 打开聊天页。
/// 每次连接都会重新走一遍（一次额外 HTTP 往返），不依赖上次缓存的 kind 直连——
/// 主机形态可能变（换端口 / 换反代 / 令牌过期后重新生成），缓存直连会把用户卡在旧形态。
library;

import 'dart:async';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart' as dsh_client;

import 'host_profile.dart';

/// 主机形态（识别结果，持久化到 [HostProfile.gatewayKind] 供下次直走）。
enum GatewayKind {
  /// fnOS fpk 网关：需要 `dsh-access` + `dsh-auth-*` 两个 cookie。
  fnosGateway('fnos-gateway'),

  /// 原生 dsh web：只需 `dsh-auth-*`。
  nativeDsh('native-dsh'),

  /// 无鉴权。
  noAuth('no-auth'),

  /// 尚未识别。
  unknown('unknown');

  const GatewayKind(this.wire);
  final String wire;

  static GatewayKind fromWire(String? wire) =>
      GatewayKind.values.firstWhere((k) => k.wire == wire, orElse: () => GatewayKind.unknown);
}

/// 识别结果。
class DetectionResult {
  const DetectionResult({
    required this.kind,
    this.cookieHeader,
    this.error,
  });

  final GatewayKind kind;

  /// 要装进 `DshConnection` 的完整 Cookie 头（可能含多个 cookie，分号分隔）。
  final String? cookieHeader;

  /// 失败时的用户可读文案；成功时为 null。
  final String? error;
}

/// fnOS 网关的令牌入口路径（与本 fpk `gateway/server.mjs` 的 `ACCESS_TOKEN_ENTRY_PATH` 一致）。
const kFnosAccessEntry = '/__access';

/// fnOS 网关第 1 层 cookie 名（`server.mjs` 的 `dsh-access`）。
const kFnosAccessCookie = 'dsh-access';

/// 探测用的 `HttpClient` 工厂（测试时可注入 `MockHttpClient`）。
typedef ProbeHttpClientFactory = HttpClient Function();

/// 识别 [host] 的形态。
///
/// [token] 为用户填的令牌（fnOS access_token 或 DSH launch token，不区分），可为空。
Future<DetectionResult> detectGateway({
  required HostProfile host,
  String? token,
  HttpClient? httpClient,
  Duration timeout = const Duration(seconds: 10),
}) async {
  // 注意 `??` 与级联的优先级：`a ?? HttpClient()..x = y` 实际等价于
  // `(a ?? HttpClient())..x = y`，会把 connectionTimeout 也写到调用方传入的
  // client 上（probe 的 8s 会覆盖 connect 的 10s）。拆开写避免误伤。
  final client = httpClient ?? HttpClient();
  final ownsClient = httpClient == null;
  if (ownsClient) client.connectionTimeout = timeout;
  try {
    if (host.allowSelfSigned && host.baseUri.scheme == 'https') {
      client.badCertificateCallback = (cert, hostName, port) => true;
    }
    final base = host.baseUri;
    final trimmed = token?.trim() ?? '';
    // 任何一步看到 401 都记下来：三种形态都没走通时优先报「令牌无效」，
    // 因为它比「主机需要令牌」更精确，而 fnOS 网关对错误令牌正是回 401。
    var tokenRejected = false;

    // ── 尝试 1：fnOS 网关 ────────────────────────────────────────────────
    if (trimmed.isNotEmpty) {
      final r1 = await _get(
        client,
        base.replace(
          path: '${base.path}$kFnosAccessEntry',
          queryParameters: {'access_token': trimmed},
        ),
        timeout: timeout,
      );
      final accessCookie = _cookieFrom(r1, kFnosAccessCookie);
      if (_isRedirect(r1.statusCode) && accessCookie != null) {
        // 过了第 1 层。第 2 层：带 dsh-access 打 `/`，网关会 302 到 /?token=…，
        // 跟一跳拿 dsh-auth cookie（最多跟 3 跳，避免循环）。
        final dshCookie = await _obtainDshCookie(client, base, accessCookie, timeout);
        if (dshCookie != null) {
          return DetectionResult(
            kind: GatewayKind.fnosGateway,
            cookieHeader: '$accessCookie; $dshCookie',
          );
        }
        // 第 1 层过了但拿不到 DSH cookie：网关在、DSH 没起来。
        return const DetectionResult(
          kind: GatewayKind.unknown,
          error: '网关已连通，但 DSH 服务未就绪，请稍后重试',
        );
      }
      // 401 = 网关的「链接无效或已过期」页（`renderTokenEntry`）。
      //
      // **不能在这里直接返回**：原生 dsh web 的 `/__access` 是 404，但别的
      // 反代/网关可能对未知路径回 401，而同一枚令牌在 `/?token=` 上是有效的。
      // 记下来继续试，三种形态都不通时才用它作最终文案。
      if (r1.statusCode == 401) tokenRejected = true;
      // 其他（404 = 原生 dsh web 没这个路径；403 = 别的网关）→ 继续尝试 2。
    }

    // ── 尝试 2：原生 dsh web ─────────────────────────────────────────────
    // `path` 必须显式带上末尾 `/`：DSH 只在 pathname 恰好是 `/` 时接受 token，
    // 而 `Uri.replace(queryParameters:)` 在 base.path 为空时不会自己补出 `/`。
    if (trimmed.isNotEmpty) {
      final r2 = await _get(
        client,
        base.replace(path: '${base.path}/', queryParameters: {'token': trimmed}),
        timeout: timeout,
      );
      final dshCookie = _dshAuthCookie(r2);
      if (_isRedirect(r2.statusCode) && dshCookie != null) {
        return DetectionResult(kind: GatewayKind.nativeDsh, cookieHeader: dshCookie);
      }
      if (r2.statusCode == 401) tokenRejected = true;
    }

    // ── 尝试 3：无鉴权 ──────────────────────────────────────────────────
    final r3 = await _get(client, base.replace(path: '${base.path}/'), timeout: timeout);
    if (r3.statusCode == 200) {
      return const DetectionResult(kind: GatewayKind.noAuth);
    }
    if (tokenRejected) {
      return const DetectionResult(
        kind: GatewayKind.unknown,
        error: '令牌无效或已过期，请检查令牌或重新复制访问链接',
      );
    }
    if (r3.statusCode == 401 || r3.statusCode == 403) {
      return const DetectionResult(kind: GatewayKind.unknown, error: '主机需要令牌，请填写访问链接或令牌');
    }
    return DetectionResult(kind: GatewayKind.unknown, error: '主机返回 HTTP ${r3.statusCode}');
  } on SocketException catch (e) {
    // 端口能路由但没人监听时 Android/Linux 报 ECONNREFUSED（111），
    // 用户看到的应当是「端口填错了」而不是含糊的「连不上」。
    final detail = '${e.message} ${e.osError?.message ?? ''}';
    if (detail.toLowerCase().contains('refused')) {
      return DetectionResult(kind: GatewayKind.unknown, error: '无法连接主机：端口没有服务在监听（连接被拒绝）');
    }
    return DetectionResult(kind: GatewayKind.unknown, error: '无法连接主机：${e.message}');
  } on HandshakeException catch (e) {
    return DetectionResult(kind: GatewayKind.unknown, error: 'TLS 握手失败：${e.message}。自签名证书请勾选「允许自签名」');
  } on HttpException catch (e) {
    return DetectionResult(kind: GatewayKind.unknown, error: '主机响应异常：${e.message}');
  } on TimeoutException catch (_) {
    return const DetectionResult(kind: GatewayKind.unknown, error: '连接超时，请检查地址与端口');
  } finally {
    if (ownsClient) client.close(force: true);
  }
}

/// 第 2 层：带网关 cookie 打 `/`，跟跳转直到拿到 `dsh-auth-*`。
Future<String?> _obtainDshCookie(
  HttpClient client,
  Uri base,
  String accessCookie,
  Duration timeout,
) async {
  var uri = base.replace(path: '${base.path}/');
  for (var hop = 0; hop < 3; hop++) {
    final r = await _get(client, uri, timeout: timeout, cookie: accessCookie);
    final dsh = _dshAuthCookie(r);
    if (dsh != null) return dsh;
    if (!_isRedirect(r.statusCode)) return null;
    final location = r.location;
    if (location == null) return null;
    uri = location.isAbsolute ? location : base.resolveUri(location);
  }
  return null;
}

Uri? _locationOf(HttpHeaders h) {
  final v = h[HttpHeaders.locationHeader];
  if (v == null || v.isEmpty) return null;
  return Uri.tryParse(v.first);
}

class _ProbeResponse {
  const _ProbeResponse(this.statusCode, this.setCookies, this.location);
  final int statusCode;
  final List<String> setCookies;
  final Uri? location;
}

Future<_ProbeResponse> _get(
  HttpClient client,
  Uri uri, {
  required Duration timeout,
  String? cookie,
}) async {
  final req = await client.getUrl(uri).timeout(timeout);
  req.followRedirects = false;
  // 不带 Origin，Accept 不要求 HTML：让网关按「非浏览器」分支返回纯文本。
  req.headers.set(HttpHeaders.acceptHeader, '*/*');
  if (cookie != null) req.headers.set(HttpHeaders.cookieHeader, cookie);
  final res = await req.close().timeout(timeout);
  // 把 body 读完（哪怕丢弃），否则连接不能复用。
  await res.drain<void>().timeout(timeout);
  return _ProbeResponse(
    res.statusCode,
    res.headers[HttpHeaders.setCookieHeader] ?? const [],
    _locationOf(res.headers),
  );
}

bool _isRedirect(int status) =>
    status == 301 || status == 302 || status == 303 || status == 307 || status == 308;

/// 从 Set-Cookie 里取指定名字的完整 `name=value`（不含属性）。
///
/// **必须带名字**：调用方把它直接当 Cookie 头的分段用（`'$a; $b'`），
/// 只返回值会得到 `ACC; dsh-auth-…`，网关的 `/dsh-access=/` 匹配不上 → 无条件 403。
String? _cookieFrom(_ProbeResponse r, String name) {
  for (final raw in r.setCookies) {
    final eq = raw.indexOf('=');
    if (eq <= 0) continue;
    if (raw.substring(0, eq).trim() == name) {
      return '$name=${raw.substring(eq + 1).split(';').first.trim()}';
    }
  }
  return null;
}

/// 取 `dsh-auth-*` 的完整 `name=value`。
String? _dshAuthCookie(_ProbeResponse r) {
  for (final raw in r.setCookies) {
    final eq = raw.indexOf('=');
    if (eq <= 0) continue;
    final name = raw.substring(0, eq).trim();
    if (name.startsWith('dsh-auth-')) return '$name=${raw.substring(eq + 1).split(';').first.trim()}';
  }
  return null;
}

/// 把识别结果装进 `DshConnection`：`DshCookie.header` 是 `name=value`，
/// 而多 cookie 头本来就是 `a=1; b=2`，所以把整串塞进 value 即可，协议包不用改。
// ignore: avoid_positional_boolean_parameters
void applyCookieHeader(dsh_client.DshConnection connection, String header) {
  final firstEq = header.indexOf('=');
  final firstSemi = header.indexOf(';');
  final nameEnd = firstSemi >= 0 && firstSemi < firstEq ? firstSemi : firstEq;
  connection.cookie = dsh_client.DshCookie(
    name: header.substring(0, nameEnd),
    value: header.substring(nameEnd + 1),
    authority: connection.baseUri.authority,
  );
}

/// 调试用：把 `header` 按 `; ` 拆开做 JSON 列表（测试断言用）。
List<String> splitCookieHeader(String header) =>
    header.split('; ').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
