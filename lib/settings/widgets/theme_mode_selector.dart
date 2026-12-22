/// 外观三态切换（跟随系统 / 浅色 / 深色）。
///
/// 官方 `通用设置 → 外观` 是三张单选卡（截图 `通用设置内部.md` §4）；
/// 原生端用 `SegmentedButton` 表达同一语义，读写 `themeModeProvider`。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../main.dart' show themeModeProvider;
import '../../shell/dsw_context.dart';
import '../../theme/dsw_tokens.dart';
import 'settings_ui.dart';

class ThemeModeSelector extends ConsumerWidget {
  const ThemeModeSelector({super.key, this.title = '外观'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final mode = ref.watch(themeModeProvider);
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(
        DswTokens.space16,
        DswTokens.space12,
        DswTokens.space16,
        DswTokens.space16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: DswTokens.fontSizeS,
              fontWeight: DswTokens.weightMedium,
              color: t.textPrimary,
            ),
          ),
          const SizedBox(height: DswTokens.space2),
          Text(
            '跟随系统，或固定为浅色 / 深色',
            style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary),
          ),
          const SizedBox(height: DswTokens.space12),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment<ThemeMode>(value: ThemeMode.system, label: Text('跟随系统')),
              ButtonSegment<ThemeMode>(value: ThemeMode.light, label: Text('浅色')),
              ButtonSegment<ThemeMode>(value: ThemeMode.dark, label: Text('深色')),
            ],
            selected: {mode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => ref.read(themeModeProvider.notifier).set(selection.first),
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              textStyle: WidgetStatePropertyAll<TextStyle>(
                TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
