/// 日志下载功能测试（落盘 / 导出 / 关于页弹层流程）。
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/shell/diag.dart';
import 'package:deepseek_harness_r/shell/log_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('日志落盘', () {
    test('redactSecrets 落盘内容同样脱敏', () {
      final String line =
          'GET http://192.0.2.12:3080/__access?access_token=SECRET123 done';
      expect(redactSecrets(line), contains('access_token=***'));
      expect(redactSecrets(line), isNot(contains('SECRET123')));
    });

    test('logFileName 格式 dshr-YYYYMMDD.log', () {
      final DateTime fixed = DateTime(2026, 11, 30, 8, 5);
      expect(logFileName(fixed), 'dshr-20261130.log');
      expect(logFileName(fixed), matches(RegExp(r'^dshr-\d{8}\.log$')));
      expect(kDiagLogDirName, 'logs');
    });
  });

  group('日志导出', () {
    const MethodChannel channel = MethodChannel(kLogExportChannel);
    final List<MethodCall> calls = <MethodCall>[];
    String? channelResult;

    setUp(() {
      calls.clear();
      channelResult = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return channelResult;
      });
    });

    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));

    test('成功：调用原生通道并返回展示路径', () async {
      channelResult = 'Download/DSHR/dshr-20261130.log';
      final LogExportResult result = await exportLogToDownloads('log line');
      expect(result.success, isTrue);
      expect(result.displayPath, 'Download/DSHR/dshr-20261130.log');
      expect(calls, hasLength(1));
      expect(calls.first.method, kLogExportMethod);
      expect(calls.first.arguments['content'], 'log line');
    });

    test('原生返回空时用默认路径兜底', () async {
      channelResult = null;
      final LogExportResult result = await exportLogToDownloads('x');
      expect(result.success, isTrue);
      expect(result.displayPath, startsWith('Download/DSHR/dshr-'));
    });

    test('异常：失败结果带 error、success=false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'ERR'));
      final LogExportResult result = await exportLogToDownloads('x');
      expect(result.success, isFalse);
      expect(result.error, isNotNull);
    });
  });
}
