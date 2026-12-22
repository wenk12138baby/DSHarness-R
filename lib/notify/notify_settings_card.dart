/// 通知分类开关卡片（0.2.4）：放进「系统权限」页，5 类开关 + 总开关联动保活。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/widgets/settings_home.dart'
    show SettingsGroupCard, SettingsHomeMetrics;
import '../shell/dsw_context.dart';
import '../theme/dsw_tokens.dart';
import 'notify_delivery.dart' show notifyPrefsProvider;

/// 通知提醒分组标题。
const String kNotifySettingsTitle = '通知提醒';
const String kNotifySettingsHint = '关闭后对应事件不会弹系统通知；正在看的会话始终不打扰';

/// 5 类开关行标签。
const String kNotifySwitchEnabled = '启用通知';
const String kNotifySwitchDone = '一轮结束';
const String kNotifySwitchFailed = '出错或被停下';
const String kNotifySwitchApproval = '需要你确认';
const String kNotifySwitchQuestion = '向你提问';

/// 通知分类开关卡片（ConsumerWidget，自读 notifyPrefsProvider）。
class NotifySettingsCard extends ConsumerWidget {
  const NotifySettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final prefs = ref.watch(notifyPrefsProvider);
    final notifier = ref.read(notifyPrefsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: DswTokens.space16, left: DswTokens.space4),
          child: Text(
            kNotifySettingsTitle,
            style: TextStyle(fontSize: DswTokens.fontSizeS, color: t.textSecondary, height: 1),
          ),
        ),
        const SizedBox(height: DswTokens.space8),
        SettingsGroupCard(
          showDividers: true,
          dividerInset: DswTokens.space12,
          dividerRightInset: DswTokens.space12,
          children: [
            _SwitchRow(
              label: kNotifySwitchEnabled,
              value: prefs.enabled,
              onChanged: notifier.setEnabled,
            ),
            if (prefs.enabled) ...[
              _SwitchRow(label: kNotifySwitchDone, value: prefs.done, onChanged: notifier.setDone),
              _SwitchRow(label: kNotifySwitchFailed, value: prefs.failed, onChanged: notifier.setFailed),
              _SwitchRow(
                label: kNotifySwitchApproval,
                value: prefs.approval,
                onChanged: notifier.setApproval,
              ),
              _SwitchRow(
                label: kNotifySwitchQuestion,
                value: prefs.question,
                onChanged: notifier.setQuestion,
              ),
            ],
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: DswTokens.space8, left: DswTokens.space4),
          child: Text(
            kNotifySettingsHint,
            style: TextStyle(
              fontSize: DswTokens.fontSizeXs,
              color: t.textSecondary,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DswTokens.space12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: DswTokens.fontSizeM,
                  color: t.textPrimary,
                  height: 1,
                ),
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
