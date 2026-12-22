/// **兼容层（M2）**：`HarnessWordmark` 已迁到公共层
/// `lib/shell/harness_wordmark.dart` —— 侧边栏品牌行与设置页首页现在共用同一枚
/// 官方字标，所以它不再是「设置页私有组件」。
///
/// 本文件只为不断掉既有 import 而存在：
///
/// ```dart
/// import 'widgets/harness_wordmark.dart';            // 设置页内部（旧路径）
/// import 'package:deepseek_harness_r/settings/widgets/harness_wordmark.dart'; // 测试（旧路径）
/// ```
///
/// 新代码请直接 import `package:deepseek_harness_r/shell/harness_wordmark.dart`。
/// 数据来源、上色规则、尺寸等说明全部随实现搬到新文件头部注释里，这里不再重复。
library;

export '../../shell/harness_wordmark.dart';
