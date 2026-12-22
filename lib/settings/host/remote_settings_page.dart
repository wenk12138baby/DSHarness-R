/// 主机区四个分区的容器：「通用设置」「模型」「内置插件」「Agent 预设」。
///
/// 四个分区都只是「读 `settings/describe` 的某个 namespace → schema 渲染 → 写回」，
/// 差异只在 ns 的归属与列表形态：
/// - 通用设置：多个固定 ns（见 `namespaces.dart` 的出处注释），逐 ns 一张卡；
/// - 模型：`llm-*` 适配器族 ns，每个 provider 一页（规格 §6.3 schema 驱动）；
/// - 内置插件：**不是 config form**，列表来自 `pluginInventory/list`（规格 §6.4）；
/// - Agent 预设：列表来自 `agentPresets/list`，默认项写 `agent-preset-registry`。
library;

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_providers.dart';
import '../../shell/dsw_context.dart';
import '../widgets/dsh_bottom_sheet.dart' show showDshNoticeSheet;
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../namespaces.dart';
import '../widgets/namespace_form_page.dart';
import '../widgets/schema_form.dart';
import '../widgets/theme_mode_selector.dart';
import '../widgets/settings_ui.dart';

/// Agent 预设清单（`agentPresets/list`）。
final agentPresetsProvider = FutureProvider<List<AgentPresetInfo>>(
  (ref) => ref.watch(dshClientProvider).listAgentPresets(),
  name: 'agentPresets',
);

/// 内置插件清单里「可展示」的行：跳过 loader 分组条目（`cordis:include`）。
List<PluginInventoryEntry> visibleInventoryEntries(PluginInventory inventory) => [
  for (final entry in inventory.entries)
    if (!entry.moduleName.startsWith('cordis:')) entry,
];

// -----------------------------------------------------------------------------
// 主机区 hub
// -----------------------------------------------------------------------------

/// 「远程主机」下面四个分区的列表页。
class RemoteSettingsPage extends ConsumerWidget {
  const RemoteSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    return SettingsScaffold(
      title: '主机设置',
      subtitle: '这台远程主机上的通用、模型、插件与 Agent 预设',
      showBack: true,
      body: ListView(
        padding: kSettingsBodyPadding,
        children: [
          SettingsCard(
            padding: const EdgeInsets.symmetric(vertical: DswTokens.space4),
            child: Column(
              children: [
                SettingsNavRow(
                  label: '通用设置',
                  subtitle: '语言、外观、字号、会话展示',
                  icon: DswIcon(DswIcons.settings, size: 18, color: t.textMenuIcon),
                  onTap: () => _push(context, const GeneralSettingsPage()),
                ),
                SettingsNavRow(
                  label: '模型',
                  subtitle: '各提供商的 API 密钥与模型目录',
                  icon: DswIcon(DswIcons.model, size: 18, color: t.textMenuIcon),
                  onTap: () => _push(context, const ModelsSettingsPage()),
                ),
                SettingsNavRow(
                  label: '内置插件',
                  subtitle: '查看内置部署的插件列表',
                  icon: DswIcon(DswIcons.plugins, size: 18, color: t.textMenuIcon),
                  onTap: () => _push(context, const BuiltinPluginsPage()),
                ),
                SettingsNavRow(
                  label: 'Agent 预设',
                  subtitle: '选择 Agent 的工具和工作方式',
                  icon: DswIcon(DswIcons.account, size: 18, color: t.textMenuIcon),
                  onTap: () => _push(context, const AgentPresetsPage()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static void _push(BuildContext context, Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }
}

// -----------------------------------------------------------------------------
// 通用设置
// -----------------------------------------------------------------------------

/// 通用设置：逐 namespace 一张卡（规格 §5.4 的行由各插件注册在各自 ns 里）。
class GeneralSettingsPage extends ConsumerWidget {
  const GeneralSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final description = ref.watch(settingsDescriptionProvider);
    return SettingsScaffold(
      title: '通用设置',
      subtitle: '语言、外观、字号与会话展示',
      showBack: true,
      body: description.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ListView(
          padding: kSettingsBodyPadding,
          children: [SettingsEmptyState(message: '读取设置失败：$error')],
        ),
        data: (data) {
          final present = [
            for (final ns in kGeneralNamespaces)
              if (data.namespaces.containsKey(ns)) ns,
          ];
          if (present.isEmpty) {
            return ListView(
              padding: kSettingsBodyPadding,
              children: const [SettingsEmptyState(message: '这台主机没有可用的通用设置项')],
            );
          }
          return ListView(
            padding: kSettingsBodyPadding,
            children: [
              const ThemeModeSelector(),
              for (final ns in present)
                _NamespaceCard(ns: ns, view: data.namespaces[ns]!),
            ],
          );
        },
      ),
    );
  }
}

/// 单个 namespace 的卡片（标题 + schema 表单，不带底部大按钮）。
class _NamespaceCard extends StatelessWidget {
  const _NamespaceCard({required this.ns, required this.view});

  final String ns;
  final SettingsNamespaceView view;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(DswTokens.space16, DswTokens.space8, DswTokens.space16, DswTokens.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSectionHeader(title: namespaceLabel(ns), topPadding: false),
          SchemaForm(
            ns: ns,
            node: view.schema,
            value: view.value,
            revision: view.writable ? view.revision : null,
            scrollable: false,
            // 原生端的外观由上方「外观」三态控件决定（`themeModeProvider`），
            // 远端 `ui-theme.preference` 只影响 Host 的 Web 界面，不重复暴露。
            hiddenFields: ns == 'ui-theme' ? const {'preference'} : const <String>{},
          ),
        ],
      ),
    );
  }
}

/// ns → 中文名（用于卡片标题；官方 label 由注册方提供，这里按规格 §5.4 表）。
String namespaceLabel(String ns) => switch (ns) {
  'locale' => '语言',
  'ui-theme' => '外观与字号',
  'ui-chat' => '会话展示',
  'ui-conversation' => '发送行为',
  'session-log-deepseek' => 'Session Log',
  'ui-settings-general' => '欢迎提示',
  _ => ns,
};

// -----------------------------------------------------------------------------
// 模型
// -----------------------------------------------------------------------------

/// 模型：每个 `llm-*` namespace 一页（规格 §6.3）。
class ModelsSettingsPage extends ConsumerWidget {
  const ModelsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final description = ref.watch(settingsDescriptionProvider);
    return SettingsScaffold(
      title: '模型',
      subtitle: '填入各提供商的 API 密钥即可使用其模型',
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
              if (isModelsNamespace(ns)) ns,
          ]..sort();
          if (namespaces.isEmpty) {
            return ListView(
              padding: kSettingsBodyPadding,
              children: const [
                SettingsEmptyState(message: '这台主机上还没有可配置的模型提供商'),
              ],
            );
          }
          return ListView(
            padding: kSettingsBodyPadding,
            children: [
              for (final ns in namespaces)
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsNavRow(
                        label: ns,
                        subtitle: 'API 密钥、地址与模型目录',
                        icon: DswIcon(DswIcons.model, size: 18, color: t.textMenuIcon),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => NamespaceFormPage(ns: ns, title: ns, subtitle: '模型提供商设置'),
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

// -----------------------------------------------------------------------------
// 内置插件
// -----------------------------------------------------------------------------

/// 内置插件：`pluginInventory/list` 的插件清单 + 该 ns 拥有的 schema（规格 §6.4）。
class BuiltinPluginsPage extends ConsumerWidget {
  const BuiltinPluginsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inventory = ref.watch(pluginInventoryProvider);
    return SettingsScaffold(
      title: '内置插件',
      subtitle: '查看内置部署的插件列表',
      showBack: true,
      body: inventory.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ListView(
          padding: kSettingsBodyPadding,
          children: [SettingsEmptyState(message: '读取插件清单失败：$error')],
        ),
        data: (snapshot) {
          final entries = visibleInventoryEntries(snapshot);
          if (entries.isEmpty) {
            return ListView(
              padding: kSettingsBodyPadding,
              children: const [SettingsEmptyState(message: '没有可显示的插件')],
            );
          }
          return ListView(
            padding: kSettingsBodyPadding,
            children: [
              SettingsCard(
                padding: const EdgeInsets.symmetric(vertical: DswTokens.space4),
                child: Column(
                  children: [
                    for (var i = 0; i < entries.length; i++)
                      _PluginRow(entry: entries[i], showDivider: i != entries.length - 1),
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

class _PluginRow extends ConsumerWidget {
  const _PluginRow({required this.entry, required this.showDivider});

  final PluginInventoryEntry entry;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final title = entry.meta?.title?.resolve('zh') ?? entry.rowId;
    final description = entry.meta?.description?.resolve('zh');
    final hasSettings = ref.watch(settingsDescriptionProvider).value?.namespaces.containsKey(entry.rowId) ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsRow(
          title: title,
          description: description ?? entry.entryId,
          showDivider: false,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DswTokens.space8,
                  vertical: DswTokens.space2,
                ),
                decoration: BoxDecoration(
                  color: t.bgMarkdownTag,
                  borderRadius: BorderRadius.circular(DswTokens.radiusXs),
                ),
                child: Text(
                  entry.rowId,
                  style: TextStyle(
                    fontFamily: DswTokens.fontFamilyCode.first,
                    fontSize: DswTokens.fontSizeXxxs,
                    color: t.textSecondary,
                  ),
                ),
              ),
              if (hasSettings)
                IconButton(
                  tooltip: '插件设置',
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => NamespaceFormPage(ns: entry.rowId, title: title, subtitle: entry.rowId),
                    ),
                  ),
                  icon: DswIcon(DswIcons.chevronRight, size: 14, color: t.textTertiary),
                ),
              Switch(
                value: entry.enabled,
                onChanged: (value) => _toggle(context, ref, value),
              ),
            ],
          ),
        ),
        if (showDivider) Divider(height: DswTokens.strokeWidth, color: t.borderL1),
      ],
    );
  }

  /// 启用 / 停用走 `pluginManager/setPluginEnabled`（经 api 层 `SettingsRepository` 封装）。
  Future<void> _toggle(BuildContext context, WidgetRef ref, bool value) async {
    final repo = ref.read(settingsRepositoryProvider);
    try {
      final result = await repo.setPluginEnabled(entry.entryId, value);
      if (!context.mounted) return;
      ref.invalidate(pluginInventoryProvider);
      if (result.error != null) {
        await showDshNoticeSheet(context, title: '操作失败', description: result.error!.code);
      }
    } on Object catch (error) {
      if (!context.mounted) return;
      await showDshNoticeSheet(context, title: '操作失败', description: '$error');
    }
  }
}

// -----------------------------------------------------------------------------
// Agent 预设
// -----------------------------------------------------------------------------

/// Agent 预设：清单（`agentPresets/list`）+ 默认项写 `agent-preset-registry`。
class AgentPresetsPage extends ConsumerWidget {
  const AgentPresetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final presets = ref.watch(agentPresetsProvider);
    final description = ref.watch(settingsDescriptionProvider);
    return SettingsScaffold(
      title: 'Agent 预设',
      subtitle: '选择 Agent 的工具和工作方式',
      showBack: true,
      body: ListView(
        padding: kSettingsBodyPadding,
        children: [
          presets.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: DswTokens.space24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => SettingsCard(
              child: SettingsEmptyState(message: '读取预设失败：$error'),
            ),
            data: (list) => SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: DswTokens.space4),
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++)
                    _PresetRow(
                      preset: list[i],
                      showDivider: i != list.length - 1,
                    ),
                ],
              ),
            ),
          ),
          if (description.value?.namespaces.containsKey(kAgentPresetRegistryNs) ?? false)
            _NamespaceCard(
              ns: kAgentPresetRegistryNs,
              view: description.value!.namespaces[kAgentPresetRegistryNs]!,
            ),
          Padding(
            padding: const EdgeInsets.only(top: DswTokens.space8),
            child: Text(
              '首个版本不支持在客户端新建预设；预设的组成由插件注册。',
              style: TextStyle(fontSize: DswTokens.fontSizeXxs, color: t.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetRow extends ConsumerWidget {
  const _PresetRow({required this.preset, required this.showDivider});

  final AgentPresetInfo preset;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsRow(
          title: preset.name ?? preset.id,
          description: preset.broken ?? preset.description,
          showDivider: false,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (preset.isDefault)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DswTokens.space8,
                    vertical: DswTokens.space2,
                  ),
                  decoration: BoxDecoration(
                    color: t.brandPrimary,
                    borderRadius: BorderRadius.circular(DswTokens.radiusFull),
                  ),
                  child: Text(
                    '新任务默认',
                    style: TextStyle(fontSize: DswTokens.fontSizeXxxs, color: t.textOnPrimaryFill),
                  ),
                )
              else
                TextButton(
                  onPressed: preset.broken == null ? () => _makeDefault(context, ref) : null,
                  child: const Text('设为默认'),
                ),
            ],
          ),
        ),
        if (showDivider) Divider(height: DswTokens.strokeWidth, color: t.borderL1),
      ],
    );
  }

  Future<void> _makeDefault(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(dshClientProvider).setDefaultAgentPreset(preset.id);
      if (!context.mounted) return;
      ref.invalidate(agentPresetsProvider);
      ref.invalidate(settingsNamespaceProvider(kAgentPresetRegistryNs));
      await showDshNoticeSheet(context, title: '已设为新任务默认预设');
    } on Object catch (error) {
      if (!context.mounted) return;
      await showDshNoticeSheet(context, title: '设置失败', description: '$error');
    }
  }
}
