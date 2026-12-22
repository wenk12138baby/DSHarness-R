/// host_form 单测：纯函数校验与解析，无需 Flutter 环境。
///
/// 表单字段（2026-11-27 定）：名称 / 地址 / 端口 / 令牌（选填）/ 访问链接（可选）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/host/host_form.dart';

void main() {
  group('tryParseBaseUri（地址 + 端口两框）', () {
    test('补 http:// 并去掉末尾斜杠', () {
      expect(tryParseBaseUri('192.0.2.5'), Uri.parse('http://192.0.2.5'));
      expect(tryParseBaseUri('192.0.2.5/'), Uri.parse('http://192.0.2.5'));
    });

    test('端口来自独立字段', () {
      expect(tryParseBaseUri('192.0.2.12', port: '3080'), Uri.parse('http://192.0.2.12:3080'));
      final uri = tryParseBaseUri('192.0.2.12', port: '3080')!;
      expect(uri.port, 3080);
      expect(uri.authority, '192.0.2.12:3080');
    });

    test('端口留空 = scheme 默认端口', () {
      expect(tryParseBaseUri('nas.local')!.port, 80);
      expect(tryParseBaseUri('nas.local', port: '')!.port, 80);
      expect(tryParseBaseUri('nas.local', port: '   ')!.port, 80);
      expect(tryParseBaseUri('https://nas.local')!.port, 443);
      expect(tryParseBaseUri('https://nas.local', port: '8443')!.port, 8443);
    });

    test('端口字段覆盖地址里带的端口', () {
      expect(tryParseBaseUri('nas.local:9999', port: '3080')!.port, 3080);
    });

    test('保留显式 scheme 与挂载路径', () {
      final uri = tryParseBaseUri('https://example.com/dsh/');
      expect(uri, Uri.parse('https://example.com:443/dsh').replace(port: 443));
      expect(uri!.path, '/dsh');
      expect(uri.scheme, 'https');
    });

    test('根部路径归一为空', () {
      expect(tryParseBaseUri('https://example.com/')!.path, '');
      expect(tryParseBaseUri('https://example.com')!.path, '');
    });

    test('去掉首尾空白', () {
      expect(tryParseBaseUri('  192.168.1.2  ', port: ' 3080 ')!.toString(), 'http://192.168.1.2:3080');
    });

    test('非法输入返回 null', () {
      expect(tryParseBaseUri(''), isNull);
      expect(tryParseBaseUri('   '), isNull);
      expect(tryParseBaseUri('ftp://example.com'), isNull);
      expect(tryParseBaseUri('http://'), isNull);
      expect(tryParseBaseUri('http://user:pass@example.com'), isNull);
      expect(tryParseBaseUri('http://example.com?token=abc'), isNull);
      expect(tryParseBaseUri('http://example.com#frag'), isNull);
    });

    test('非法端口返回 null', () {
      expect(tryParseBaseUri('nas.local', port: 'abc'), isNull);
      expect(tryParseBaseUri('nas.local', port: '0'), isNull);
      expect(tryParseBaseUri('nas.local', port: '65536'), isNull);
      expect(tryParseBaseUri('nas.local', port: '-1'), isNull);
      expect(tryParseBaseUri('nas.local', port: '65535'), isNotNull);
      expect(tryParseBaseUri('nas.local', port: '1'), isNotNull);
    });
  });

  group('splitBaseUri（编辑时回填两框）', () {
    test('默认端口回填空字符串', () {
      expect(splitBaseUri(Uri.parse('http://nas.local')), (address: 'nas.local', port: ''));
      expect(splitBaseUri(Uri.parse('https://nas.local')), (address: 'https://nas.local', port: ''));
    });

    test('显式端口回填数字', () {
      expect(
        splitBaseUri(Uri.parse('http://192.0.2.12:3080')),
        (address: '192.0.2.12', port: '3080'),
      );
    });

    test('https 把 scheme 写进地址框（否则会被降级成 http）', () {
      expect(
        splitBaseUri(Uri.parse('https://nas.local:8443')),
        (address: 'https://nas.local', port: '8443'),
      );
    });

    test('挂载路径并进地址框', () {
      expect(
        splitBaseUri(Uri.parse('https://example.com:8443/dsh')),
        (address: 'https://example.com/dsh', port: '8443'),
      );
    });

    test('IPv6 字面量加方括号', () {
      expect(splitBaseUri(Uri.parse('http://[::1]:3080')), (address: '[::1]', port: '3080'));
    });

    test('与 tryParseBaseUri 互为逆运算', () {
      for (final source in [
        'http://192.0.2.12:3080',
        'https://nas.local:8443/dsh',
        'http://10.0.0.2',
      ]) {
        final uri = Uri.parse(source);
        final split = splitBaseUri(uri);
        expect(tryParseBaseUri(split.address, port: split.port), uri, reason: source);
      }
    });
  });

  group('tryParseAccessLink（访问链接拆三框）', () {
    test('fnOS 网关链接：拆出地址/端口/令牌', () {
      final link = tryParseAccessLink('http://192.0.2.12:3080/__access?access_token=abc123');
      expect(link, isNotNull);
      expect(link!.baseUri, Uri.parse('http://192.0.2.12:3080'));
      expect(link.baseUri.scheme, 'http');
      expect(link.baseUri.host, '192.0.2.12');
      expect(link.baseUri.port, 3080);
      expect(link.baseUri.path, '');
      expect(link.token, 'abc123');
      expect(link.isFnosEntry, isTrue);
    });

    test('fnOS 链接带挂载路径时保留路径', () {
      final link = tryParseAccessLink('http://nas.local:3080/dsh/__access?access_token=t');
      expect(link!.baseUri.path, '/dsh');
      expect(link.token, 't');
      expect(link.isFnosEntry, isTrue);
    });

    test('原生 dsh web 链接：/?token= 也认', () {
      final link = tryParseAccessLink('http://192.0.2.5:13900/?token=launch-xyz');
      expect(link!.token, 'launch-xyz');
      expect(link.baseUri, Uri.parse('http://192.0.2.5:13900'));
      expect(link.isFnosEntry, isFalse);
    });

    test('裸地址：没令牌', () {
      final link = tryParseAccessLink('http://nas.local:3080/');
      expect(link!.token, '');
      expect(link.baseUri, Uri.parse('http://nas.local:3080'));
      expect(link.isFnosEntry, isFalse);
    });

    test('没写 scheme 也认（自动补 http://）', () {
      final link = tryParseAccessLink('192.0.2.12:3080/__access?access_token=x');
      expect(link!.token, 'x');
      expect(link.baseUri.scheme, 'http');
    });

    test('去掉首尾空白与换行（复制粘贴常带）', () {
      final link = tryParseAccessLink('  http://nas.local:3080/__access?access_token=abc\n ');
      expect(link!.token, 'abc');
    });

    test('空串 / 非法返回 null', () {
      expect(tryParseAccessLink(''), isNull);
      expect(tryParseAccessLink('   '), isNull);
      expect(tryParseAccessLink('ftp://nas.local/__access?access_token=x'), isNull);
      expect(tryParseAccessLink('http://user:pw@nas.local/'), isNull);
      expect(tryParseAccessLink('http://nas.local/#frag'), isNull);
    });

    test('拆出的三框能再拼回同一个 base URI', () {
      final link = tryParseAccessLink('http://192.0.2.12:3080/__access?access_token=abc')!;
      final split = splitBaseUri(link.baseUri);
      expect(split, (address: '192.0.2.12', port: '3080'));
      expect(tryParseBaseUri(split.address, port: split.port), link.baseUri);
    });
  });

  group('validate', () {
    test('五字段全合法时无错误', () {
      final result = validate(
        name: '家里的 NAS',
        address: '192.0.2.12',
        port: '3080',
        token: 'abc123',
        accessLink: 'http://192.0.2.12:3080/__access?access_token=abc123',
      );
      expect(result.isValid, isTrue);
      expect(result.toString(), contains('name: null'));
    });

    test('名称为空 / 全空白报错', () {
      expect(validate(name: '', address: 'http://a.com').nameError, '请填写名称');
      expect(validate(name: '   ', address: 'http://a.com').nameError, '请填写名称');
    });

    test('名称过长报错（>40 字）', () {
      expect(validate(name: 'a' * 40, address: 'http://a.com').nameError, isNull);
      expect(validate(name: 'a' * 41, address: 'http://a.com').nameError, '名称不能超过 40 个字符');
    });

    test('地址为空报错', () {
      expect(validate(name: 'x', address: '').addressError, '请填写地址');
    });

    test('只允许 http/https', () {
      expect(validate(name: 'x', address: 'ftp://a.com').addressError, '只支持 http:// 或 https://');
    });

    test('地址带 query 报错', () {
      expect(
        validate(name: 'x', address: 'http://a.com?token=t').addressError,
        '地址不能带 ? 或 #，令牌请填到「令牌」或「访问链接」',
      );
    });

    test('地址带 userinfo 报错', () {
      expect(validate(name: 'x', address: 'http://u:p@a.com').addressError, '地址里不能包含用户名或密码');
    });

    test('无 host 的地址报错', () {
      final result = validate(name: 'x', address: 'http://');
      expect(result.addressError, isNotNull);
      expect(result.isValid, isFalse);
    });

    test('端口可空 / 必须是 1–65535', () {
      expect(validate(name: 'x', address: 'a.com').portError, isNull);
      expect(validate(name: 'x', address: 'a.com', port: '').portError, isNull);
      expect(validate(name: 'x', address: 'a.com', port: '8080').portError, isNull);
      expect(validate(name: 'x', address: 'a.com', port: 'abc').portError, '端口必须是数字');
      expect(validate(name: 'x', address: 'a.com', port: '0').portError, '端口范围 1–65535');
      expect(validate(name: 'x', address: 'a.com', port: '70000').portError, '端口范围 1–65535');
    });

    test('令牌可空', () {
      expect(validate(name: 'x', address: 'a.com').tokenError, isNull);
      expect(validate(name: 'x', address: 'a.com', token: '').tokenError, isNull);
      expect(validate(name: 'x', address: 'a.com', token: '   ').tokenError, isNull);
    });

    test('令牌含空白报错', () {
      expect(validate(name: 'x', address: 'a.com', token: 'a b').tokenError, '令牌不能包含空格或换行');
      expect(validate(name: 'x', address: 'a.com', token: 'a\nb').tokenError, '令牌不能包含空格或换行');
    });

    test('访问链接可空', () {
      expect(validate(name: 'x', address: 'a.com').accessLinkError, isNull);
      expect(validate(name: 'x', address: 'a.com', accessLink: '').accessLinkError, isNull);
      expect(validate(name: 'x', address: 'a.com', accessLink: '   ').accessLinkError, isNull);
    });

    test('访问链接合法时不报错（哪怕地址框还没填好）', () {
      final result = validate(
        name: 'x',
        address: '',
        accessLink: 'http://192.0.2.12:3080/__access?access_token=abc',
      );
      expect(result.accessLinkError, isNull);
      // 地址仍要用户填/被自动填好，所以这里地址错误照报。
      expect(result.addressError, '请填写地址');
    });

    test('访问链接非法时报链接错误', () {
      expect(
        validate(name: 'x', address: 'a.com', accessLink: 'ftp://a/__access?access_token=x')
            .accessLinkError,
        '访问链接只支持 http:// 或 https://',
      );
      expect(
        validate(name: 'x', address: 'a.com', accessLink: 'http://u:p@a/__access').accessLinkError,
        '访问链接里不能包含用户名或密码',
      );
    });

    test('多个字段同时非法时都返回错误', () {
      final result = validate(name: '', address: '', port: 'x', token: 'a b');
      expect(result.isValid, isFalse);
      expect(result.nameError, isNotNull);
      expect(result.addressError, isNotNull);
      expect(result.portError, isNotNull);
      expect(result.tokenError, isNotNull);
    });
  });
}
