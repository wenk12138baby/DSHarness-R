import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_exceptions.dart';

void main() {
  group('mapApiError', () {
    test('transport / protocol / closed 都映射成网络异常', () {
      expect(mapApiError(const DshTransportException('boom')), isA<ApiNetworkException>());
      expect(mapApiError(const DshCarrierLostException('lost')), isA<ApiNetworkException>());
      expect(mapApiError(const DshProtocolException('bad frame')), isA<ApiNetworkException>());
      expect(mapApiError(const DshClosedException()), isA<ApiNetworkException>());
    });

    test('HTTP 401 / 403 映射成认证异常并保留状态码', () {
      final unauthorized = mapApiError(const DshHttpException(401, 'no cookie'));
      expect(unauthorized, isA<ApiAuthException>());
      expect((unauthorized as ApiAuthException).statusCode, 401);

      final forbidden = mapApiError(const DshHttpException(403, 'fence'));
      expect((forbidden as ApiAuthException).statusCode, 403);
    });

    test('其他 HTTP 状态码映射成网络异常', () {
      final mapped = mapApiError(const DshHttpException(500, 'internal'));
      expect(mapped, isA<ApiNetworkException>());
      expect(mapped, isNot(isA<ApiAuthException>()));
    });

    test('carrier 拒绝映射成认证异常并保留 refusalCode', () {
      final mapped = mapApiError(const DshCarrierRefusedException('ACCOUNT_AUTH_REQUIRED', 'expired'));
      expect(mapped, isA<ApiAuthException>());
      expect((mapped as ApiAuthException).refusalCode, 'ACCOUNT_AUTH_REQUIRED');
    });

    test('settings/conflict 映射成冲突异常并解析 details', () {
      final error = mapApiError(
        const DshRemoteException('settings/conflict', 'revision moved', {
          'ns': 'ui-theme',
          'expected': 3,
          'actual': 5,
        }),
      );
      expect(error, isA<ApiConflictException>());
      final conflict = error as ApiConflictException;
      expect(conflict.namespace, 'ui-theme');
      expect(conflict.expectedRevision, 3);
      expect(conflict.actualRevision, 5);
      expect(conflict.code, 'settings/conflict');
    });

    test('其他 Host 错误保留 code 与 details', () {
      final mapped = mapApiError(
        const DshRemoteException('session/not-found', 'no such session', {'sessionId': 's1'}),
      );
      expect(mapped, isA<ApiRemoteException>());
      expect((mapped as ApiRemoteException).code, 'session/not-found');
      expect(mapped.details, {'sessionId': 's1'});
      expect(mapped, isNot(isA<ApiConflictException>()));
    });

    test('已经是 ApiException 的原样透出', () {
      const original = ApiNetworkException('already mapped');
      expect(mapApiError(original), same(original));
    });
  });

  group('guardApi', () {
    test('把底层异常转成 ApiException', () async {
      await expectLater(
        guardApi<void>(() async => throw const DshHttpException(401, 'nope')),
        throwsA(isA<ApiAuthException>()),
      );
    });

    test('透出 ApiException 且不重复包装', () async {
      const original = ApiRemoteException('x', 'y');
      Object? caught;
      try {
        await guardApi<void>(() async => throw original);
      } on Object catch (error) {
        caught = error;
      }
      expect(caught, same(original));
    });

    test('成功值原样返回', () async {
      expect(await guardApi(() async => 42), 42);
    });
  });

  group('mapApiErrorStream', () {
    test('把流上的错误映射成 ApiException', () async {
      final stream = mapApiErrorStream<int>(
        Stream<int>.error(const DshTransportException('down')),
      );
      await expectLater(stream, emitsError(isA<ApiNetworkException>()));
    });

    test('正常值不受影响', () async {
      final stream = mapApiErrorStream(Stream.fromIterable([1, 2, 3]));
      expect(await stream.toList(), [1, 2, 3]);
    });
  });

  group('异常类型层次', () {
    test('SettingsConflictException 是 ApiConflictException 的子类型', () {
      const error = SettingsConflictException('again', namespace: 'ui-theme');
      expect(error, isA<ApiConflictException>());
      expect(error, isA<ApiRemoteException>());
      expect(error, isA<ApiException>());
      expect(error.code, 'settings/conflict');
    });
  });
}
