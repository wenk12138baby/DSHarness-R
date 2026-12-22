/// 把 App 私有目录里的最新日志导出到手机公共「下载」文件夹。
///
/// Android 10+ 写 `MediaStore.Downloads` 不需要任何权限（用户已确认用此方案），
/// 因此不改 Manifest、不弹权限框。原生侧通过 `MainActivity.kt` 的
/// `com.wenkbaby.dshr2/log` MethodChannel 实现 MediaStore INSERT + 写字节。
library;

import 'package:flutter/services.dart';

import 'diag.dart' show diag, logFileName;

/// 原生导出通道（与 MainActivity.kt 同名）。
const String kLogExportChannel = 'com.wenkbaby.dshr2/log';

/// 原生方法名。
const String kLogExportMethod = 'exportLogToDownloads';

/// 导出结果。
class LogExportResult {
  const LogExportResult({required this.success, required this.displayPath, this.error});

  final bool success;

  /// 保存后的展示路径，如 `Download/DSHR/dshr-20261130.log`。
  final String displayPath;

  /// 失败原因（成功时 null）。
  final String? error;
}

/// 把最新一份私有日志导出到公共 Download/DSHR/。
///
/// 参数是**日志内容**（Dart 侧读文件后传入），原生只负责 MediaStore 写入——
/// 这样 Dart 侧文件 IO 可单测，原生只做最小写入。
Future<LogExportResult> exportLogToDownloads(String content) async {
  final String name = logFileName();
  try {
    const MethodChannel channel = MethodChannel(kLogExportChannel);
    final Object? result = await channel.invokeMethod<String>(
      kLogExportMethod,
      <String, Object?>{'fileName': name, 'content': content},
    );
    final String path = result is String && result.isNotEmpty
        ? result
        : 'Download/DSHR/$name';
    diag('log.export', 'ok', path);
    return LogExportResult(success: true, displayPath: path);
  } on Object catch (error) {
    diag('log.export', 'failed', error);
    return LogExportResult(success: false, displayPath: '', error: error.toString());
  }
}
