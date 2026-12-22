/// lib/api 的统一错误模型。
///
/// UI 层（原生侧边栏 / 设置页）只应看到 [ApiException] 家族，不直接依赖
/// `package:dsh_client` 的 `DshException` 家族。映射规则见 [mapApiError]，
/// 出处：`packages/dsh_client/lib/src/errors.dart` 的 sealed `DshException`。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';

/// 所有 api 层异常的基类。
sealed class ApiException implements Exception {
  const ApiException(this.message, {this.cause});

  /// 可直接展示给用户的中文/英文说明。
  final String message;

  /// 原始底层异常（排障用，不要直接展示）。
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// 链路问题：socket/DNS/TLS/超时、协议帧损坏、连接被关闭。
/// 这类失败重试或重连可能自愈。
final class ApiNetworkException extends ApiException {
  const ApiNetworkException(super.message, {super.cause});
}

/// 认证/授权问题：HTTP 401（cookie 缺失或过期）、403（Host/Origin 信任栅栏），
/// 或 carrier 明确拒绝且重试无效（账号过期、peer 身份变更、连接被顶掉、Host 版本不兼容）。
/// 需要用户重新登录或处理，不要自动重试。
final class ApiAuthException extends ApiException {
  const ApiAuthException(super.message, {this.statusCode, this.refusalCode, super.cause});

  /// HTTP 状态码（401 / 403），来自 carrier 拒绝时可能为 null。
  final int? statusCode;

  /// [DshCarrierRefusedException.code]，例如 `ACCOUNT_AUTH_REQUIRED`。
  final String? refusalCode;
}

/// Host 明确返回的业务错误（`{ok: false, error: {code, message, details}}`）。
class ApiRemoteException extends ApiException {
  const ApiRemoteException(super.message, this.code, {this.details = const {}, super.cause});

  /// Host 的稳定错误码，例如 `settings/rejected`、`session/not-found`。
  final String code;

  /// Host 的 `error.details`（结构随错误码变化）。
  final Map<String, Object?> details;

  @override
  String toString() => 'ApiRemoteException($code): $message';
}

/// 乐观并发冲突：`settings/conflict`（revision 已变）。
///
/// [SettingsRepository.updateNamespace] 内部已做「重读 revision → 重放 patch」一次；
/// 第二次仍冲突才抛 [SettingsConflictException]。
class ApiConflictException extends ApiRemoteException {
  // ignore: use_super_parameters — 父类有位置参数（错误码），super 参数不可用。
  const ApiConflictException(
    String message, {
    this.namespace = '',
    this.expectedRevision,
    this.actualRevision,
    Map<String, Object?> details = const {},
    Object? cause,
  }) : super(message, SettingsErrors.conflict, details: details, cause: cause);

  /// 冲突的 settings 命名空间。
  final String namespace;

  /// 提交时携带的 revision。
  final int? expectedRevision;

  /// Host 报告的实际 revision。
  final int? actualRevision;
}

/// 设置写入在「重读 → 重放」之后仍然冲突（并发编辑过于频繁）。
final class SettingsConflictException extends ApiConflictException {
  const SettingsConflictException(
    super.message, {
    super.namespace,
    super.expectedRevision,
    super.actualRevision,
    super.details,
    super.cause,
  });
}

/// `settings`（以及本层用到的其他）Remote 命名空间的稳定错误码。
abstract final class SettingsErrors {
  /// revision 已变，需重读后重放。
  static const conflict = 'settings/conflict';

  /// 未注册 / 格式错 / 只读 / schema 校验失败 / 存储失败 / 被 home patch 覆盖。
  static const rejected = 'settings/rejected';

  /// 本层自定义：describe 里没有这个命名空间（对应插件可能没启用）。
  static const unknownNamespace = 'settings/unknown-namespace';

  /// 本层自定义：当前 Host/连接不支持该能力（例如永久删除会话）。
  static const unavailable = 'unavailable';
}

/// 把 `dsh_client` 的异常映射成本层异常。
///
/// 映射表（依据 `dsh_client/lib/src/errors.dart` 的文档注释与 HTTP 语义）：
/// * [DshTransportException] / [DshCarrierLostException] / [DshProtocolException] /
///   [DshClosedException] → [ApiNetworkException]（重试可能自愈）
/// * [DshHttpException] 401/403 → [ApiAuthException]；其他状态码 → [ApiNetworkException]
/// * [DshCarrierRefusedException] → [ApiAuthException]（保留 [ApiAuthException.refusalCode]）
/// * [DshRemoteException] 且 code == `settings/conflict` → [ApiConflictException]
/// * 其他 [DshRemoteException] → [ApiRemoteException]
ApiException mapApiError(Object error) {
  if (error is ApiException) return error;
  return switch (error) {
    DshHttpException(:final statusCode, :final message) => statusCode == 401 || statusCode == 403
        ? ApiAuthException(message, statusCode: statusCode, cause: error)
        : ApiNetworkException(message, cause: error),
    DshCarrierRefusedException(:final code, :final message) => ApiAuthException(
      message,
      refusalCode: code,
      cause: error,
    ),
    DshTransportException(:final message) => ApiNetworkException(message, cause: error),
    DshCarrierLostException(:final message) => ApiNetworkException(message, cause: error),
    DshProtocolException(:final message) => ApiNetworkException(message, cause: error),
    DshClosedException(:final message) => ApiNetworkException(message, cause: error),
    DshRemoteException(:final code, :final message, :final details) =>
      code == SettingsErrors.conflict
          ? ApiConflictException(
              message,
              namespace: switch (details['ns']) {
                final String ns => ns,
                _ => '',
              },
              expectedRevision: switch (details['expected']) {
                final num n => n.toInt(),
                _ => null,
              },
              actualRevision: switch (details['actual']) {
                final num n => n.toInt(),
                _ => null,
              },
              details: details,
              cause: error,
            )
          : ApiRemoteException(message, code, details: details, cause: error),
    _ => ApiRemoteException(error.toString(), 'unknown', cause: error),
  };
}

/// 执行 [body]，把 `dsh_client` 的异常统一转成 [ApiException]。
///
/// [ApiException] 原样透出（不会重复包装）。
Future<T> guardApi<T>(Future<T> Function() body) async {
  try {
    return await body();
  } on ApiException {
    rethrow;
  } on Object catch (error) {
    throw mapApiError(error);
  }
}

/// 给一条流套上错误映射：`dsh_client` 的流用 `addError(DshException)` 报告失败。
Stream<T> mapApiErrorStream<T>(Stream<T> source) => source.transform(
  StreamTransformer<T, T>.fromHandlers(
    handleError: (Object error, StackTrace stackTrace, EventSink<T> sink) => sink.addError(mapApiError(error), stackTrace),
  ),
);
