/// gateway_detector 单测：用本地 `HttpServer` 模拟三种主机形态。
///
/// 这里**不 mock HttpClient**，而是起真的 `dart:io` 服务器 —— 探测逻辑的
/// 关键就在 HTTP 状态码 / Set-Cookie / Location 三者的组合，mock 掉传输层
/// 等于把要验证的东西验证没了。
///
/// 被模拟的三种形态（与生产代码 `GatewayKind` 一一对应）：
///
/// 1. **fnOS 网关**（`gateway/server.mjs`）
///    - `GET /__access?access_token=<正确>` → 302 + `Set-Cookie: dsh-access=…`，`Location: /`
///    - `GET /__access?access_token=<错误>` → 401（`renderTokenEntry` 的「链接无效」页）
///    - `GET /` 无 `dsh-access` cookie → 403（`renderAccessDenied`）
///    - `GET /` 有 `dsh-access` 无 `dsh-auth-*` → 302 `Location: /?token=<launch>`
///    - `GET /?token=<launch>` → 303 + `Set-Cookie: dsh-auth-…`
/// 2. **原生 dsh web**
///    - `GET /__access…` → 404（没有这个路由）
///    - `GET /?token=<launch>` → 303 + `Set-Cookie: dsh-auth-…`
///    - `GET /` 无 cookie → 401
/// 3. **无鉴权**：`GET /` → 200
library;

import 'dart:convert';
import 'dart:io';

import 'package:dsh_client/dsh_client.dart' show DshConnection;
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/host/gateway_detector.dart';
import 'package:deepseek_harness_r/host/host_profile.dart';

const _accessToken = 'acc-token-123';
const _launchToken = 'launch-456';
const _dshCookieName = 'dsh-auth-abc';
const _dshCookieValue = 'v1.payload.sig';

HostProfile _host(Uri baseUri) => HostProfile(
  id: 'h1',
  name: '测试主机',
  baseUri: baseUri,
  createdAt: DateTime(2026, 1, 1),
  lastUsedAt: DateTime(2026, 1, 1),
);

/// 一次被模拟的请求（供断言用）。
class SeenRequest {
  SeenRequest(this.method, this.uri, this.cookie);
  final String method;
  final Uri uri;
  final String? cookie;

  @override
  String toString() => '$method ${uri.path}${uri.hasQuery ? '?${uri.query}' : ''} cookie=$cookie';
}

/// 三种形态的假主机。
///
/// `kind` 取 `fnos` / `native` / `noauth`。
class FakeHost {
  FakeHost._(this._server, this.kind);

  final HttpServer _server;
  final String kind;
  final List<SeenRequest> seen = [];

  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server.port}');

  static Future<FakeHost> start(String kind) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final host = FakeHost._(server, kind);
    server.listen(host._handle);
    return host;
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final uri = request.uri;
    final cookie = request.headers.value(HttpHeaders.cookieHeader);
    seen.add(SeenRequest(request.method, uri, cookie));
    final res = request.response;

    void redirect(int status, String location, {String? setCookie}) {
      res.statusCode = status;
      res.headers.set(HttpHeaders.locationHeader, location);
      if (setCookie != null) res.headers.set(HttpHeaders.setCookieHeader, setCookie);
      res.close();
    }

    void send(int status, [String body = '']) {
      res.statusCode = status;
      res.write(body);
      res.close();
    }

    final hasAccessCookie = cookie != null && cookie.contains('dsh-access=$_accessToken');
    final hasDshCookie = cookie != null && cookie.contains('$_dshCookieName=');

    switch (kind) {
      case 'fnos':
        if (uri.path.endsWith('/__access')) {
          if (uri.queryParameters['access_token'] == _accessToken) {
            redirect(
              302,
              '/',
              setCookie: 'dsh-access=$_accessToken; Max-Age=2592000; Path=/; HttpOnly; SameSite=Lax',
            );
          } else {
            send(401, '链接无效或已过期');
          }
          return;
        }
        // 第 1 层门禁：没有 dsh-access 一律 403。
        if (!hasAccessCookie) {
          send(403, 'DeepSeek Harness: 需要从飞牛桌面打开，或使用局域网访问令牌。');
          return;
        }
        if (uri.queryParameters['token'] != null) {
          if (uri.queryParameters['token'] == _launchToken && !hasDshCookie) {
            redirect(
              303,
              './',
              setCookie: '$_dshCookieName=$_dshCookieValue; Max-Age=2592000; Path=/; HttpOnly; SameSite=Strict',
            );
          } else {
            send(401, 'unauthorized');
          }
          return;
        }
        // 第 2 层：没有 dsh-auth cookie 就 302 到带 token 的地址。
        if (!hasDshCookie) {
          redirect(302, '/?token=$_launchToken');
          return;
        }
        send(200, '<html>index</html>');
      case 'native':
        if (uri.path.endsWith('/__access')) {
          send(404, 'not found');
          return;
        }
        if (uri.queryParameters['token'] != null) {
          if (uri.queryParameters['token'] == _launchToken && !hasDshCookie) {
            redirect(
              303,
              './',
              setCookie: '$_dshCookieName=$_dshCookieValue; Max-Age=2592000; Path=/; HttpOnly; SameSite=Strict',
            );
          } else {
            send(401, 'unauthorized');
          }
          return;
        }
        send(hasDshCookie ? 200 : 401, hasDshCookie ? '<html>index</html>' : 'unauthorized');
      case 'noauth':
        send(200, '<html>index</html>');
      default:
        send(500, 'bad fake kind');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // `TestWidgetsFlutterBinding` 会装一个「所有 HTTP 都回 400」的
  // `HttpOverrides`（防止单测误打真网络）。这里要打的是**本机回环**上的
  // `HttpServer`，所以必须摘掉它，否则每个请求都是 400，探测永远失败。
  setUp(() => HttpOverrides.global = null);
  tearDown(() => HttpOverrides.global = null);

  group('三种形态识别', () {
    test('fnOS 网关：先换 dsh-access，再跟一跳拿 dsh-auth', () async {
      final fake = await FakeHost.start('fnos');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri),
        token: _accessToken,
        httpClient: client,
      );

      expect(result.kind, GatewayKind.fnosGateway);
      expect(result.error, isNull);
      expect(result.cookieHeader, 'dsh-access=$_accessToken; $_dshCookieName=$_dshCookieValue');
      expect(splitCookieHeader(result.cookieHeader!), [
        'dsh-access=$_accessToken',
        '$_dshCookieName=$_dshCookieValue',
      ]);

      // 第 1 层：令牌入口被访问且带对了 query。
      expect(fake.seen.first.uri.path, '/__access');
      expect(fake.seen.first.uri.queryParameters['access_token'], _accessToken);
      // 第 2 层：带 dsh-access 打 `/`（校验门禁没被绕过）。
      expect(fake.seen[1].uri.path, '/');
      expect(fake.seen[1].cookie, contains('dsh-access=$_accessToken'));
      // 跟跳转后的 `/?token=` 也必须继续带 dsh-access（门禁每请求都要）。
      expect(fake.seen[2].uri.queryParameters['token'], _launchToken);
      expect(fake.seen[2].cookie, contains('dsh-access=$_accessToken'));
    });

    test('原生 dsh web：/__access 404 后回退到 /?token=', () async {
      final fake = await FakeHost.start('native');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri),
        token: _launchToken,
        httpClient: client,
      );

      expect(result.kind, GatewayKind.nativeDsh);
      expect(result.error, isNull);
      expect(result.cookieHeader, '$_dshCookieName=$_dshCookieValue');
      expect(splitCookieHeader(result.cookieHeader!), hasLength(1));
      // 只用了两次请求：404 一次、token 换 cookie 一次。
      expect(fake.seen, hasLength(2));
      expect(fake.seen[1].uri.queryParameters['token'], _launchToken);
      // 请求路径必须是 `/`（DSH 只在 pathname 恰好为 / 时接受 token）。
      expect(fake.seen[1].uri.path, '/');
    });

    test('无鉴权：GET / 200，不需要令牌', () async {
      final fake = await FakeHost.start('noauth');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(host: _host(fake.baseUri), httpClient: client);

      expect(result.kind, GatewayKind.noAuth);
      expect(result.error, isNull);
      expect(result.cookieHeader, isNull);
    });

    test('无鉴权形态下即使填了令牌也识别为 no-auth（不会误判）', () async {
      final fake = await FakeHost.start('noauth');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri),
        token: 'whatever',
        httpClient: client,
      );
      expect(result.kind, GatewayKind.noAuth);
    });
  });

  group('失败文案', () {
    test('fnOS 令牌错误 → 「令牌无效或已过期」', () async {
      final fake = await FakeHost.start('fnos');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri),
        token: 'wrong-token',
        httpClient: client,
      );

      expect(result.kind, GatewayKind.unknown);
      expect(result.cookieHeader, isNull);
      expect(result.error, contains('令牌无效或已过期'));
    });

    test('原生 dsh web 令牌错误 → 「令牌无效或已过期」', () async {
      final fake = await FakeHost.start('native');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri),
        token: 'wrong-token',
        httpClient: client,
      );

      expect(result.kind, GatewayKind.unknown);
      expect(result.error, contains('令牌无效'));
    });

    test('需要令牌但没填 → 提示填令牌', () async {
      final fake = await FakeHost.start('native');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(host: _host(fake.baseUri), httpClient: client);

      expect(result.kind, GatewayKind.unknown);
      expect(result.error, contains('主机需要令牌'));
    });

    test('地址解析不了 → 「无法连接主机」', () async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(Uri.parse('http://no-such-host-for-test.invalid:3080')),
        token: 'x',
        httpClient: client,
        timeout: const Duration(seconds: 5),
      );

      expect(result.kind, GatewayKind.unknown);
      expect(result.error, contains('无法连接主机'));
    });

    test('端口没人监听 → 文案点明「连接被拒绝」', () async {
      // 先占一个端口再释放，保证这个端口一定没人监听。
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = probe.port;
      await probe.close();

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(Uri.parse('http://127.0.0.1:$deadPort')),
        token: 'x',
        httpClient: client,
        timeout: const Duration(seconds: 5),
      );

      expect(result.kind, GatewayKind.unknown);
      expect(result.error, contains('无法连接主机'));
      expect(result.error, contains('拒绝'));
    });

    test('带挂载路径的主机：探测路径保留前缀', () async {
      final fake = await FakeHost.start('noauth');
      addTearDown(fake.close);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final result = await detectGateway(
        host: _host(fake.baseUri.replace(path: '/dsh')),
        httpClient: client,
      );
      expect(result.kind, GatewayKind.noAuth);
      expect(fake.seen.single.uri.path, '/dsh/');
    });
  });

  group('applyCookieHeader', () {
    test('多 cookie 整串装进 DshConnection，header 原样可用', () {
      final connection = DshConnection(Uri.parse('http://127.0.0.1:3080'));
      addTearDown(connection.close);

      applyCookieHeader(connection, 'dsh-access=ACC; $_dshCookieName=$_dshCookieValue');

      expect(connection.cookie, isNotNull);
      // 协议层只发 cookie.header，所以它必须与探测拿到的 Cookie 头完全一致。
      expect(connection.cookie!.header, 'dsh-access=ACC; $_dshCookieName=$_dshCookieValue');
      expect(connection.cookie!.authority, '127.0.0.1:3080');
    });

    test('单 cookie 也正确（原生形态）', () {
      final connection = DshConnection(Uri.parse('http://127.0.0.1:3080'));
      addTearDown(connection.close);

      applyCookieHeader(connection, '$_dshCookieName=$_dshCookieValue');
      expect(connection.cookie!.header, '$_dshCookieName=$_dshCookieValue');
    });
  });

  group('GatewayKind wire 名', () {
    test('往返一致，未知值退化为 unknown', () {
      for (final kind in GatewayKind.values) {
        expect(GatewayKind.fromWire(kind.wire), kind);
      }
      expect(GatewayKind.fromWire('fnos-gateway'), GatewayKind.fnosGateway);
      expect(GatewayKind.fromWire('native-dsh'), GatewayKind.nativeDsh);
      expect(GatewayKind.fromWire('no-auth'), GatewayKind.noAuth);
      expect(GatewayKind.fromWire('whatever'), GatewayKind.unknown);
      expect(GatewayKind.fromWire(null), GatewayKind.unknown);
    });
  });

  group('splitCookieHeader', () {
    test('按 "; " 拆分并去空', () {
      expect(splitCookieHeader('a=1; b=2'), ['a=1', 'b=2']);
      expect(splitCookieHeader('a=1'), ['a=1']);
      expect(splitCookieHeader(''), isEmpty);
    });
  });

  test('探测请求不带 Origin（否则 DSH 的 Origin 围栏会 403）', () async {
    final seenOrigin = <String?>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      seenOrigin.add(request.headers.value('origin'));
      request.response.statusCode = 200;
      await request.response.close();
    });

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final result = await detectGateway(
      host: _host(Uri.parse('http://127.0.0.1:${server.port}')),
      httpClient: client,
    );

    expect(result.kind, GatewayKind.noAuth);
    expect(seenOrigin, everyElement(isNull));
  });

  test('探测完把 body 读干净（连接可复用，不泄 FD）', () async {
    var served = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      served++;
      request.response.write(jsonEncode({'ok': true, 'padding': 'x' * 512}));
      await request.response.close();
    });

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final result = await detectGateway(
      host: _host(Uri.parse('http://127.0.0.1:${server.port}')),
      httpClient: client,
    );

    expect(result.kind, GatewayKind.noAuth);
    expect(served, 1);
    // 同一个 client 还能继续发请求（复用而不是被 force-close）。
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/again'));
    final res = await req.close();
    await res.drain<void>();
    expect(res.statusCode, 200);
    expect(served, 2);
  });
}
