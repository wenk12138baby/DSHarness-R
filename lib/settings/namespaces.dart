/// 设置分区的 namespace 常量与「哪些 ns 属于哪个分区」的判定。
///
/// 出处（只读源码，逐条核对）：
/// - `general` 的分区**自身没有字段**，行由各功能插件注册（规格 §5.4 / §6.2）：
///   * `locale` ← `dsh-client-locale/lib/types/locale-settings.d.ts:4`
///     `LOCALE_SETTINGS_NAMESPACE = "locale"`；
///   * `ui-theme` ← `dsh-client-ui-theme/lib/types/theme-settings.d.ts:6`
///     `THEME_SETTINGS_NAMESPACE = "ui-theme"`；
///   * `ui-chat` ← `dsh-client-ui-chat/lib/types/chat-settings.d.ts:4`
///     `CHAT_SETTINGS_NAMESPACE = "ui-chat"`；
///   * `ui-conversation` ← `dsh-client-ui-conversation/lib/types/submission-settings.d.ts:4`
///     `CONVERSATION_SETTINGS_NAMESPACE = "ui-conversation"`；
///   * `session-log-deepseek` ← 规格 §7(e)（general 里的「上传 Session Log」开关）；
///   * `ui-settings-general` ← `dsh-client-ui-settings-models/lib/types/onboarding-copy.d.ts:2`
///     `WELCOME_NOTICE_SETTINGS_NAMESPACE = "ui-settings-general"`（欢迎提示开关）。
/// - `models` 是 **schema 驱动、按 provider 分 namespace**（规格 §6.3）：
///   适配器族 `llm-pi-ai`（`dsh_client/lib/src/providers_api.dart:29`
///   `const String piAiSettingsNs = 'llm-pi-ai'`）、`llm-deepseek-api-key`
///   （`dsh-llm-deepseek-api-key/lib/types/index.d.ts:6` `name = "llm-deepseek-api-key"`）、
///   `llm-deepseek-account` 等，统一以 `llm-` 前缀识别。
/// - `plugins` 分区**不是 config form**：只有一个 `settings.plugins.tab`
///   （`id:'all'` 插件列表），数据来自 `pluginInventory/list`（规格 §6.4）。
///   插件卡片的 `entryId` 去掉 `include:` 前缀就是它自己的 settings ns
///   （`PluginInventoryEntry.rowId`，`engine_settings_api.dart` 注释
///   「the row's settings namespace」）。
/// - `agent-presets` 的落盘 ns 是 `agent-preset-registry`，字段 `selectedDefault`
///   （`features_api.dart` 的 `setDefaultAgentPreset` 逐字使用）。
/// - 第三方插件页：`plugins.item` 注册方用**自己的** ns
///   （README 规格 §7.2 的 `ctx.configForms.whileServed([NS, ...])`），
///   命名空间名 = 包自己声明，没有统一前缀；因此第三方插件区按
///   「不属于上面任何已知分区」的剩余 ns 识别。
library;

/// `general` 分区按 order 排列（规格 §5.4 的 order 列）。
const List<String> kGeneralNamespaces = [
  'locale', // order 0  语言
  'ui-theme', // order 10/11  外观 + 字号
  'ui-chat', // order 12/17  工作步骤展示 / 链接打开方式
  'ui-conversation', // order 20  繁忙时的发送行为
  'session-log-deepseek', // order 90  Session Log 上传
  'ui-settings-general', // 欢迎提示开关
];

/// `models` 分区的 namespace 前缀（各 provider 一个 ns）。
const String kModelsNamespacePrefix = 'llm-';

/// `agent-presets` 分区的 namespace。
const String kAgentPresetRegistryNs = 'agent-preset-registry';

/// 已知的「主机区 / 内置分区」namespace，用于把剩余 ns 归给第三方插件。
const Set<String> kHostSectionNamespaces = {
  ...kGeneralNamespaces,
  kAgentPresetRegistryNs,
};

/// 是否属于 `models` 分区。
bool isModelsNamespace(String ns) => ns.startsWith(kModelsNamespacePrefix);

/// 是否属于第三方插件注册的设置页。
///
/// 判据（用户 2026-11-27 确认的兜底策略）：既不是 general 的固定 ns，
/// 也不是 `llm-*` 模型适配器，也不是 agent-preset-registry，且不是
/// `plugin:` / `plugins.` 这类内置前缀 —— 剩下的都按第三方插件页列出，
/// 名称取 ns 本身。
bool isThirdPartyPluginNamespace(String ns) {
  if (ns.isEmpty) return false;
  if (kHostSectionNamespaces.contains(ns)) return false;
  if (isModelsNamespace(ns)) return false;
  if (ns.startsWith('plugin:') || ns.startsWith('plugins.')) return false;
  return true;
}
