/// 便捷扩展：从 BuildContext 直接取当前主题令牌。
///
/// 放在 shell 层是因为 `lib/theme/` 由 theme 子智能体维护，不往里加东西；
/// 各 UI 子智能体 `import '../shell/dsw_context.dart'` 即可用 `context.dsw`。
library;

import 'package:material_ui/material_ui.dart';

import '../theme/dsw_tokens.dart';

extension DswTokensX on BuildContext {
  /// 当前 Brightness 对应的令牌（浅/深）。
  DswTokens get dsw => DswTokens.of(Theme.of(this).brightness);
}
