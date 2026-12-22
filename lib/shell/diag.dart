/// 统一诊断日志：release 包在真机上也能用 `adb logcat -s flutter` 看到。
///
/// ## 为什么不用 `debugPrint`
///
/// `debugPrint` 在 release 构建里被树摇（`debugPrint` 内部走
/// `debugPrintThrottled`，而整条打印链路只在 debug/profile 下被使用），
/// release 包上 `adb logcat` **看不到任何一行**。`dart:developer` 的
/// [log] 不同：它落到 Dart VM 的 `developer` 服务，Android 引擎把
/// `log()` 转发为 `__android_log_write(ANDROID_LOG_INFO, "flutter", ...)`，
/// 于是 release 下 `adb logcat -s flutter` 稳定可见，tag 就是消息里带的
/// `name`。代价只有一条：**不许加依赖**，所以只用 SDK 自带能力。
///
/// ## 统一格式
///
/// 每条日志的 tag 前缀固定为 [kDiagTagPrefix]（`DSHR/`），后面接调用方给的
/// 短标签，例如 `DSHR/bridge.open`。真机上按模块过滤：
///
/// ```bash
/// adb logcat -s flutter | grep 'DSHR/bridge'
/// ```
///
/// ## 脱敏
///
/// 日志会出现在用户机器上，也可能被贴到 issue 里。凡是可能带令牌的文本
/// （URL、JS 返回、异常信息）一律先过 [redactSecrets]；整条 URL 用
/// [redactUrl] 只留 origin + path，query 整体丢弃。规则见两个函数的注释，
/// 单测在 `test/shell/diag_test.dart`。
///
/// 日志是**旁路**：任何格式化 / 编码异常都必须被吞掉，绝不能影响主流程
/// （见 [diag] 的 try/catch）。
library;

import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, FlutterExceptionHandler;

import 'package:path_provider/path_provider.dart';

/// 所有诊断日志的 tag 前缀。
const String kDiagTagPrefix = 'DSHR/';

/// 会被打码的 query 参数名（小写比较）。
///
/// 只认「参数名整体等于其中一项」，所以 `?monkey=` 不会被误伤；列表覆盖官方
/// web 的登录参数（`token` / `access_token`）以及常见的鉴权 / 会话键。
const Set<String> kDiagSecretParams = <String>{
  'token',
  'access_token',
  'refresh_token',
  'id_token',
  'auth',
  'authorization',
  'password',
  'secret',
  'api_key',
  'apikey',
  'key',
  'cookie',
  'session',
  'sessionid',
};

/// query / 表单里 `name=value` 的匹配（只看 `? & ;` 之后的名字，避免误伤值里
/// 恰好出现的 `key=`）。
///
/// 组 1：分隔符；组 2：参数名；组 3：值。
final RegExp _secretParamPattern = RegExp(
  r'''([?&;])([A-Za-z0-9_\-]+)=([^&\s"']*)''',
);

/// `Authorization: Bearer xxx` / 裸 `Bearer xxx` 的令牌部分。
final RegExp _bearerPattern = RegExp(
  r'(Bearer\s+)[A-Za-z0-9._~+/=\-]+',
  caseSensitive: false,
);

/// `Cookie:` / `Set-Cookie:` 整行的值。
final RegExp _cookieHeaderPattern = RegExp(
  r'((?:set-)?cookie)\s*:\s*[^\n]*',
  caseSensitive: false,
);

/// 把文本里疑似令牌的内容打码，其余原样保留。
///
/// 规则（顺序固定，先具体后笼统）：
/// 1. `?token=abc` / `?access_token=abc` / `&api_key=abc` → `?token=***`
///    （只打码 [kDiagSecretParams] 里的参数名，其它 query 参数保留）；
/// 2. `Authorization: Bearer abc` → `Bearer ***`；
/// 3. `Cookie: a=b` / `Set-Cookie: a=b` → `Cookie: ***`。
///
/// 空串 / 无命中时原样返回，不抛。
String redactSecrets(String text) {
  if (text.isEmpty) return text;
  var result = text.replaceAllMapped(_secretParamPattern, (Match m) {
    final String name = m.group(2) ?? '';
    if (!kDiagSecretParams.contains(name.toLowerCase())) {
      return m.group(0) ?? '';
    }
    return '${m.group(1)}$name=***';
  });
  result = result.replaceAllMapped(
    _bearerPattern,
    (Match m) => '${m.group(1)}***',
  );
  result = result.replaceAllMapped(
    _cookieHeaderPattern,
    (Match m) => '${m.group(1)}: ***',
  );
  return result;
}

/// 日志里只保留 URL 的 `scheme://host[:port]/path`，query 整体丢弃。
///
/// 「不要打印完整 URL 的 query」是硬要求：`?token=xxxx` 是登录凭据，即使打码
/// 也没有诊断价值。这里只留一条 `?…` 标记表示「原本有 query」，需要细看时用
/// [redactSecrets] 打码后再打。
///
/// 解析失败时退回 [redactSecrets]（宁可少打，也不原样带出令牌）。
String redactUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return redactSecrets(url);
  final StringBuffer buffer = StringBuffer('${uri.scheme}://${uri.host}');
  if (uri.hasPort) buffer.write(':${uri.port}');
  buffer.write(uri.path.isEmpty ? '/' : uri.path);
  if (uri.hasQuery) buffer.write('?…');
  if (uri.hasFragment) buffer.write('#…');
  return buffer.toString();
}

/// 写一条诊断日志。
///
/// [tag] 是模块短标签（如 `bridge.open`），最终 tag 为 `DSHR/<tag>`；
/// [message] 是给人看的一句话，[extra] 放返回码 / 关键值（`== null` 时不拼）。
///
/// 永不影响主流程：任何异常都在内部吞掉。
void diag(String tag, String message, [Object? extra]) {
  try {
    final String name = tag.startsWith(kDiagTagPrefix)
        ? tag
        : '$kDiagTagPrefix$tag';
    final String line = extra == null ? message : '$message | $extra';
    final String safe = redactSecrets(line);
    dev.log(safe, name: name);
    // 旁路落盘：失败绝不影响主流程（queue 内部也吞异常）。
    unawaited(_appendLine(name, safe));
  } on Object {
    // 诊断日志是旁路，绝不向上抛。
  }
}

// ── 落盘（供「关于 → 下载日志」导出）────────────────────────────────────────

/// 日志私有目录名（在 `getApplicationDocumentsDirectory()` 下）。
const String kDiagLogDirName = 'logs';

/// 日志文件名前缀：`dshr-YYYYMMDD.log`。
const String kDiagLogFilePrefix = 'dshr-';
const String kDiagLogFileExt = '.log';

/// 最多保留多少个日志文件。
const int kDiagLogKeepCount = 3;

/// 写队列：diag() 是同步的、可能被并发调用，串行写避免互相踩。
Future<void> _writeQueue = Future<void>.value();

/// 日志文件名（纯函数，便于单测）：`dshr-YYYYMMDD.log`。
String logFileName([DateTime? now]) =>
    '$kDiagLogFilePrefix${_dateStamp(now)}$kDiagLogFileExt';

String _dateStamp([DateTime? now]) {
  final DateTime d = now ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}'
      '${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';
}

String _timeStamp([DateTime? now]) {
  final DateTime d = now ?? DateTime.now();
  return '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}:'
      '${d.second.toString().padLeft(2, '0')}.'
      '${d.millisecond.toString().padLeft(3, '0')}';
}

Future<Directory> _logDir() async {
  final Directory base = await getApplicationDocumentsDirectory();
  return Directory('${base.path}/$kDiagLogDirName');
}

/// 当前日志文件（今天的那份）。
Future<File> currentLogFile() async {
  final Directory dir = await _logDir();
  return File('${dir.path}/$kDiagLogFilePrefix${_dateStamp()}$kDiagLogFileExt');
}

/// 串行追加一行：`HH:MM:SS.mmm [DSHR/tag] message`。
Future<void> _appendLine(String name, String message) {
  _writeQueue = _writeQueue.catchError((Object _) {}).then((_) async {
    try {
      final File file = await currentLogFile();
      await file.parent.create(recursive: true);
      await file.open(mode: FileMode.append).then((RandomAccessFile raf) async {
        try {
          await raf.writeString('${_timeStamp()} [$name] $message\n');
        } finally {
          await raf.close();
        }
      });
    } on Object {
      // 落盘失败静默。
    }
  });
  return _writeQueue;
}

/// 轮转：清掉 3 天前的日志，只留最近 [kDiagLogKeepCount] 个文件。
/// App 启动时调用一次即可（`bootstrapActiveHost` 附近）。
Future<void> rotateLogs() async {
  try {
    final Directory dir = await _logDir();
    if (!dir.existsSync()) return;
    final List<FileSystemEntity> entities = dir.listSync();
    final List<File> files = entities
        .whereType<File>()
        .where((File f) => f.path.endsWith(kDiagLogFileExt))
        .toList()
      ..sort((File a, File b) => b.path.compareTo(a.path));
    for (final File f in files.skip(kDiagLogKeepCount)) {
      try {
        await f.delete();
      } on Object {
        // 单个删除失败忽略。
      }
    }
  } on Object {
    // 轮转失败静默。
  }
}

/// 记录一次异常（`_eval` 失败、JS 桥异常等），格式 `error: <异常>`。
void diagError(String tag, String message, Object error) {
  diag(tag, '$message error', error);
}

/// 把 Flutter 框架捕获的未处理异常（如「Tried to modify a provider while the
/// widget tree was building」）也接进同一份可下载日志。
///
/// 这类异常 ordinarily 只出现在 `adb logcat` 的 `E flutter` 里，不经过 diag()；
/// 真机反馈「主机设置打不开」时它是关键证据，所以必须落盘。安装一次即可：
/// `FlutterError.onError = installFlutterErrorLogging;` 会先保留框架默认输出
/// （`FlutterError.dumpErrorToConsole`），再写文件。
void installFlutterErrorLogging() {
  final FlutterExceptionHandler? previous = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    // 保留默认行为（logcat 仍能看到 E flutter），避免改变调试体验。
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.dumpErrorToConsole(details);
    }
    final Object error = details.exception;
    final String stack = details.stack?.toString() ?? '';
    diagError(
      'flutter',
      'UNHANDLED ${error.runtimeType}: ${error.toString()}',
      stack,
    );
  };
}

/// Zone 未捕获异常回调（供 `runZonedGuarded` 使用）。
void onZoneError(Object error, StackTrace stack) {
  diagError('zone', 'UNHANDLED ${error.runtimeType}: ${error.toString()}', stack);
}
