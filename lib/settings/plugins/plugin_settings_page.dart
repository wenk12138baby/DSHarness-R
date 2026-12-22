/// 插件区：第三方插件注册的设置页（schema 驱动动态表单）。
///
/// 判定见 `lib/settings/namespaces.dart` 的 [isThirdPartyPluginNamespace]：
/// 官方 `settings` 槽位里，第三方插件通过 `settings.section` 注册自己的页面，
/// 每个页面读自己的 namespace（规格 §7.2 的
/// `ctx.configForms.whileServed([NS, ...])`）。这些 ns 没有统一前缀，因此
/// 用「排除已知主机区 ns」的方式识别；导航 label 官方由注册方本地化，
/// 这里退回 ns 本身。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_providers.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../namespaces.dart';
import '../widgets/namespace_form_page.dart';
import '../widgets/settings_ui.dart';

/// 第三方插件设置页列表。
class PluginSettingsPage extends ConsumerWidget {
  const PluginSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final description = ref.watch(settingsDescriptionProvider);
    return SettingsScaffold(
      title: '插件',
      subtitle: '已注册设置页的第三方插件',
      showBack: true,
      body: description.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ListView(
          padding: kSettingsBodyPadding,
          children: [SettingsEmptyState(message: '读取设置失败：$error')],
        ),
        data: (data) {
          final namespaces = [
            for (final ns in data.keys)
              if (isThirdPartyPluginNamespace(ns)) ns,
          ]..sort();
          if (namespaces.isEmpty) {
            return ListView(
              padding: kSettingsBodyPadding,
              children: const [
                SettingsEmptyState(
                  icon: DswIcon(DswIcons.plugins, size: 24),
                  message: '还没有第三方插件注册设置页',
                ),
              ],
            );
          }
          return ListView(
            padding: kSettingsBodyPadding,
            children: [
              SettingsCard(
                padding: const EdgeInsets.symmetric(vertical: DswTokens.space4),
                child: Column(
                  children: [
                    for (var i = 0; i < namespaces.length; i++)
                      SettingsNavRow(
                        label: namespaces[i],
                        subtitle: '插件设置',
                        icon: DswIcon(DswIcons.plugins, size: 18, color: t.textMenuIcon),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => NamespaceFormPage(
                              ns: namespaces[i],
                              title: namespaces[i],
                              subtitle: '插件设置',
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
