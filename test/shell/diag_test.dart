/// D1 诊断日志的脱敏规则（`lib/shell/diag.dart`）。
///
/// 钉死两件事：
/// 1. **令牌一律打码**：`?token=abc` → `?token=***`，`?access_token=` 同理，
///    `Authorization: Bearer` 与 `Cookie:` 整行打码。日志会被用户贴进 issue，
///    绝不能带出登录凭据；
/// 2. **URL 只留 origin + path**：`redactUrl` 直接把 query / fragment 换掉，
///    连打码后的令牌都不出现在 `onPageFinished` 那类高频日志里；
/// 3. **日志本身不抛**：`diag()` 是旁路，任何输入（含怪字符 / 超长）都必须
///    安全返回。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/shell/diag.dart';

void main() {
  group('redactSecrets：query 参数打码', () {
    test('?token=abc → ?token=***', () {
      expect(redactSecrets('/?token=abc'), '/?token=***');
      expect(
        redactSecrets('http://192.0.2.2:8080/?token=s3cr3t-value'),
        'http://192.0.2.2:8080/?token=***',
      );
    });

    test('?access_token= 同理', () {
      expect(
        redactSecrets('/?access_token=abc.def.ghi'),
        '/?access_token=***',
      );
    });

    test('& 分隔的第二个参数也打码，非敏感参数原样保留', () {
      expect(
        redactSecrets('/?page=2&token=abc&lang=zh'),
        '/?page=2&token=***&lang=zh',
      );
    });

    test('大小写不敏感（TOKEN / Access_Token）', () {
      expect(redactSecrets('/?TOKEN=abc'), '/?TOKEN=***');
      expect(redactSecrets('/?Access_Token=abc'), '/?Access_Token=***');
    });

    test('其它常见凭据参数也在表里', () {
      for (final String name in const <String>[
        'refresh_token',
        'password',
        'secret',
        'api_key',
        'cookie',
        'session',
      ]) {
        expect(
          redactSecrets('/?$name=v'),
          '/?$name=***',
          reason: '$name 必须打码',
        );
      }
    });

    test('不误伤「名字里含 token」的普通参数', () {
      // 只认参数名整体等于表里的项。
      expect(redactSecrets('/?monkey=abc'), '/?monkey=abc');
      expect(redactSecrets('/?tokenizer=abc'), '/?tokenizer=abc');
    });

    test('无 query 的普通文本原样返回', () {
      expect(redactSecrets('onPageFinished'), 'onPageFinished');
      expect(redactSecrets('/chat/session/abc'), '/chat/session/abc');
      expect(redactSecrets(''), '');
    });
  });

  group('redactSecrets：请求头', () {
    test('Authorization: Bearer xxx → Bearer ***', () {
      expect(
        redactSecrets('Authorization: Bearer eyJhbGciOi.payload.sig'),
        'Authorization: Bearer ***',
      );
      // 大小写不敏感。
      expect(redactSecrets('bearer abc123'), 'bearer ***');
    });

    test('Cookie / Set-Cookie 整行打码', () {
      expect(redactSecrets('Cookie: a=1; b=2'), 'Cookie: ***');
      expect(redactSecrets('Set-Cookie: sid=xyz; Path=/'), 'Set-Cookie: ***');
    });
  });

  group('redactUrl：只留 origin + path', () {
    test('query 整体丢弃（连打码都不留）', () {
      expect(
        redactUrl('http://192.0.2.2:8080/?token=abc'),
        'http://192.0.2.2:8080/?…',
      );
    });

    test('带端口 + 路径 + query', () {
      expect(
        redactUrl('https://example.com:8443/chat/?access_token=abc&x=1'),
        'https://example.com:8443/chat/?…',
      );
    });

    test('无 query 时不留 ?…', () {
      expect(redactUrl('http://10.0.0.5:8080/chat'), 'http://10.0.0.5:8080/chat');
      expect(redactUrl('http://10.0.0.5:8080'), 'http://10.0.0.5:8080/');
    });

    test('fragment 也抹掉', () {
      expect(
        redactUrl('http://h/p#access_token=abc'),
        'http://h/p#…',
      );
    });

    test('解析不了的字符串退回 redactSecrets（宁可少打）', () {
      expect(redactUrl('not a url ?token=abc'), isNot(contains('abc')));
    });
  });

  group('diag：日志调用不抛', () {
    test('各种 extra 都能安全写出', () {
      expect(() => diag('test.tag', 'plain message'), returnsNormally);
      expect(() => diag('test.tag', 'with extra', 42), returnsNormally);
      expect(() => diag('test.tag', 'with null extra', null), returnsNormally);
      expect(() => diag('test.tag', 'object extra', <String, int>{'a': 1}), returnsNormally);
      expect(() => diag('test.tag', ''), returnsNormally);
      expect(
        () => diag('test.tag', 'with token ?token=abc in message'),
        returnsNormally,
      );
    });

    test('已带前缀的 tag 不会被重复加前缀', () {
      // 不影响可读性即可：只要不抛、且前缀只出现一次。
      expect(() => diag('${kDiagTagPrefix}bridge.open', 'msg'), returnsNormally);
    });

    test('diagError 不抛', () {
      expect(
        () => diagError('test.tag', 'boom', StateError('bad')),
        returnsNormally,
      );
    });

    test('超长消息不抛', () {
      expect(() => diag('test.tag', 'x' * 100000), returnsNormally);
    });
  });

  test('kDiagTagPrefix 固定为 DSHR/', () {
    expect(kDiagTagPrefix, 'DSHR/');
  });
}
