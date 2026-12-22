/// ConnectionFactory 单测：WebView 入口 URL 的形态分支 + connect 的识别/持久化。
///
/// 这里最要紧的一条是「WebView 不能加载不带令牌的裸地址」—— 那正是用户实测
/// 0.1.0 报 403 的路径（fnOS 网关门禁对没有 dsh-access 的 `/` 直接 403）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/connection_factory.dart';
import 'package:deepseek_harness_r/host/gateway_detector.dart';
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_repository.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';

HostProfile _host(String id, {String gatewayKind = 'unknown'}) => HostProfile(
  id: id,
  name: '测试 $id',
  baseUri: Uri.parse('http://192.0.2.12:3080'),
  gatewayKind: gatewayKind,
  createdAt: DateTime(2026, 1, 1),
  lastUsedAt: DateTime(2026, 1, 1),
);

Future<HostRepository> _repo() async {
  SharedPreferences.setMockInitialValues({});
  return HostRepository(prefs: await SharedPreferences.getInstance(), secrets: InMemorySecretStore());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HttpOverrides.global = null);

  group('webUrlFor', () {
    late HostRepository repo;
    late ConnectionFactory factory;

    setUp(() async {
      repo = await _repo();
      factory = ConnectionFactory(hosts: repo);
    });

    test('fnOS 网关 → /__access?access_token=（WebView 自己走完两级登录）', () {
      final host = _host('a', gatewayKind: 'fnos-gateway');
      final url = factory.webUrlFor(host, token: 'tok');

      expect(url.path, '/__access');
      expect(url.queryParameters, {'access_token': 'tok'});
      expect(url.scheme, 'http');
      expect(url.port, 3080);
      // 绝不能把 access_token 当 token 用。
      expect(url.queryParameters.containsKey('token'), isFalse);
    });

    test('原生 dsh web → /?token=', () {
      final host = _host('a', gatewayKind: 'native-dsh');
      final url = factory.webUrlFor(host, token: 'tok');

      expect(url.path, '/');
      expect(url.queryParameters, {'token': 'tok'});
    });

    test('无鉴权 → 裸 baseUri（不带令牌）', () {
      final host = _host('a', gatewayKind: 'no-auth');
      final url = factory.webUrlFor(host, token: 'tok');

      expect(url.query, isEmpty);
      expect(url.toString(), 'http://192.0.2.12:3080');
    });

    test('kind 未识别 → 退回 /?token=（老行为）', () {
      final host = _host('a');
      final url = factory.webUrlFor(host, token: 'tok');

      expect(url.path, '/');
      expect(url.queryParameters, {'token': 'tok'});
    });

    test('没有令牌 → 裸 baseUri（不拼空 query）', () {
      final host = _host('a', gatewayKind: 'fnos-gateway');
      expect(factory.webUrlFor(host, token: null).toString(), 'http://192.0.2.12:3080');
      expect(factory.webUrlFor(host, token: '   ').toString(), 'http://192.0.2.12:3080');
    });

    test('显式 kind 覆盖 host 上持久化的 kind', () {
      final host = _host('a', gatewayKind: 'native-dsh');
      final url = factory.webUrlFor(host, token: 't', kind: GatewayKind.fnosGateway);
      expect(url.path, '/__access');
    });

    test('挂载路径保留在两种形态下', () {
      final host = HostProfile(
        id: 'a',
        name: 'n',
        baseUri: Uri.parse('http://nas.local:3080/dsh'),
        gatewayKind: 'fnos-gateway',
        createdAt: DateTime(2026),
        lastUsedAt: DateTime(2026),
      );
      expect(factory.webUrlFor(host, token: 't').path, '/dsh/__access');

      final native = host.copyWith(gatewayKind: 'native-dsh');
      final url = factory.webUrlFor(native, token: 't');
      expect(url.path, '/dsh/');
      expect(url.queryParameters, {'token': 't'});
    });

    test('webUrlForHost 用仓库里的**最新** profile（不是调用方手里的旧快照）', () async {
      // 关键回归：activate() 拿到的 HostProfile 可能还是 gatewayKind=unknown
      // 的旧快照；若直接拿它拼 URL，fnOS 用户会被送进不带令牌的裸地址 → 403。
      final saved = await repo.save(_host('a'));
      await repo.save(saved, token: 'tok-stored');
      await repo.setGatewayKind('a', 'fnos-gateway');

      // 传进去的是 kind 还是 unknown 的旧对象。
      final stale = saved.copyWith(gatewayKind: 'unknown');
      final url = await factory.webUrlForHost(stale);

      expect(url.path, '/__access', reason: '必须按仓库里的最新 kind 拼');
      expect(url.queryParameters, {'access_token': 'tok-stored'});
    });

    test('webUrlForHost 主机已被删除时退回传入对象', () async {
      final url = await factory.webUrlForHost(_host('ghost', gatewayKind: 'native-dsh'));
      expect(url.toString(), 'http://192.0.2.12:3080');
    });
  });

  group('connect 的形态持久化', () {
    late HostRepository repo;

    setUp(() async {
      repo = await _repo();
    });

    test('识别成功把 gatewayKind 写回仓库并回调', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        // 一个「无鉴权」形态的主机：GET / 200。
        request.response.statusCode = 200;
        await request.response.close();
      });

      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      final factory = ConnectionFactory(hosts: repo, readyTimeout: const Duration(milliseconds: 300));
      GatewayKind? detected;
      // mux 连不上（假服务器没有 WS），但识别结果必须已经落库。
      await expectLater(
        factory.connect(host, onDetected: (kind) => detected = kind),
        throwsA(isA<DshHostUnavailableException>()),
      );

      expect(detected, GatewayKind.noAuth);
      expect(repo.byId('a')!.gatewayKind, GatewayKind.noAuth.wire);
    });

    test('识别失败也写回 unknown（让下次重新探测）', () async {
      // 一个确定没人监听的端口。
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = probe.port;
      await probe.close();

      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:$deadPort'),
          gatewayKind: 'fnos-gateway', // 旧值
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      final factory = ConnectionFactory(hosts: repo, readyTimeout: const Duration(milliseconds: 300));
      await expectLater(
        factory.connect(host),
        throwsA(isA<DshHostUnavailableException>()),
      );

      expect(repo.byId('a')!.gatewayKind, 'unknown');
    });

    test('连不上时抛的是带用户文案的异常，不是裸 SocketException', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = probe.port;
      await probe.close();

      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:$deadPort'),
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      final factory = ConnectionFactory(hosts: repo, readyTimeout: const Duration(milliseconds: 300));
      try {
        await factory.connect(host);
        fail('应当抛 DshHostUnavailableException');
      } on DshHostUnavailableException catch (error) {
        expect(error.message, contains('无法连接主机'));
        expect(error.host.id, 'a');
        expect(error.toString(), contains('DshHostUnavailableException'));
      }
    });
  });

  group('probe', () {
    test('能连 → 返回 null', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = 200;
        await request.response.close();
      });

      final repo = await _repo();
      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      expect(await ConnectionFactory(hosts: repo).probe(host), isNull);
    });

    test('连不上 → 返回具体文案而不是 bool', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = probe.port;
      await probe.close();

      final repo = await _repo();
      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:$deadPort'),
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      final error = await ConnectionFactory(hosts: repo).probe(host);
      expect(error, isNotNull);
      expect(error, contains('无法连接主机'));
    });

    test('表单里刚填的令牌（还没落库）也能用于探测', () async {
      var sawAccess = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path.endsWith('/__access') &&
            request.uri.queryParameters['access_token'] == 'fresh') {
          sawAccess = true;
          request.response.statusCode = 302;
          request.response.headers.set('location', '/');
          request.response.headers.set('set-cookie', 'dsh-access=fresh; Path=/');
          await request.response.close();
          return;
        }
        final cookie = request.headers.value(HttpHeaders.cookieHeader) ?? '';
        if (!cookie.contains('dsh-access=fresh')) {
          request.response.statusCode = 403;
          await request.response.close();
          return;
        }
        if (request.uri.queryParameters['token'] != null) {
          request.response.statusCode = 303;
          request.response.headers.set('location', './');
          request.response.headers.set('set-cookie', 'dsh-auth-x=v1.s; Path=/');
          await request.response.close();
          return;
        }
        request.response.statusCode = 302;
        request.response.headers.set('location', '/?token=L');
        await request.response.close();
      });

      final repo = await _repo();
      final host = await repo.save(
        HostProfile(
          id: 'a',
          name: 'n',
          baseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          createdAt: DateTime(2026),
          lastUsedAt: DateTime(2026),
        ),
      );

      // 不传 token 时仓库里没有 → 提示需要令牌。
      expect(await ConnectionFactory(hosts: repo).probe(host), contains('主机需要令牌'));
      // 传了表单令牌 → 识别成功，返回 null。
      expect(await ConnectionFactory(hosts: repo).probe(host, token: 'fresh'), isNull);
      expect(sawAccess, isTrue);
    });
  });
}
