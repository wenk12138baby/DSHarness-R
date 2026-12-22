/// 侧边栏「全局面板」注册表：对应官方 `sidebar.panellist` 槽位的注册项。
///
/// 官方事实（`@deepseek-ai/*` 0.2.2-rc.5）：
/// * `dsh-client-ui-sidebar/src/client/SidebarRoot.tsx` 用
///   `renderSlot('sidebar.panellist', { size, active })` 画导航行；
///   注册项带 `id`（必须等于对应 `main` 槽的 key）、`order`（升序）、
///   `label`（函数，由侧边栏 `resolveSlotLabel` 解析，缺失退回 id）。
/// * `dsh-client-ui-plugin-manager/src/client/index.ts:167-173`：
///   `id: PANEL_ID = 'plugins'`、`order: 0`、`label: () => t('panel')`（zh「插件」）。
/// * `dsh-client-ui-schedule/src/client/index.ts:240-247`：
///   `id: PANEL_ID = 'schedules'`、`order: 10`、`label: () => t('panel')`（zh「自动化任务」）。
/// * 0.2.2-rc.5 只有这两处 `sidebar.panellist` 注册；`FIXED_PANEL_ID = 'plugins'`
///   永不进入「更多」菜单的自定义列表（`panel-pins.ts`）。
///
/// **协议能不能拿到？** 三个来源，可靠性递减：
///  1. `GET /dsh-go/v1/inventory`（dsh-go 桥接，Tier B）——`slots['sidebar.panellist']`
///     的 occupant 带 `cell`（= 面板 id）、`order`、`label`；`packages[].panels`
///     直接列出包声明的面板 id。这是唯一「真·运行时注册表」，但要求 Host 装了
///     `dsh-go-bridge`，stock Host 返回 404。
///  2. `GET /` 的 `__DSH_BOOT__`（Tier A）——只给出「哪些包加载了浏览器半边」，
///     不给出面板 id/order/label。只能按已知包名映射（见 [knownPanels]）。
///  3. 静态表——官方 0.2.2-rc.5 的固定两项。
///
/// 本实现按 1 → 2 → 3 逐级降级，并在 [SidebarRegistry.lastSource] 里报告实际
/// 用到了哪一级，UI 可据此决定是否显示「更多 / 插件市场 / 记忆系统」这类
/// 官方并不存在的入口。
///
/// 依据的 dsh_client 接口：
/// * `readClientInventory()` / `readBridgeInventory()` / `readWebBoot()` →
///   `client_inventory_api.dart:469-514`；
/// * `BridgeInventory.slots` / `BridgePackage.panels` → 同文件 `:241-318`；
/// * `ClientSlotOccupant.cell/order/label` → 同文件 `:194-238`；
/// * `listBundles()`（`pluginManager/listBundles`）→ `plugins_api.dart:639-645`。
library;

import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';

import 'api_exceptions.dart';

/// 一个侧边栏面板入口。
class SidebarPanelEntry {
  const SidebarPanelEntry({required this.id, required this.order, required this.label, this.source = ''});

  /// 面板 id，等于 `main` 槽注册的 key（`plugins` / `schedules`）。
  final String id;

  /// 升序；同序保持注册顺序。
  final int order;

  /// 已解析的展示文案（官方 `resolveSlotLabel`，缺省退回 [id]）。
  final String label;

  /// 这条记录的来源：`bridge` / `boot` / `static`。
  final String source;

  @override
  String toString() => 'SidebarPanelEntry($id, order=$order, "$label", $source)';
}

/// 注册表来源。
enum SidebarPanelSource {
  /// 请求失败（或 carrier 不支持读页面）。
  none,

  /// 静态兜底：官方 0.2.2-rc.5 的固定两项。
  staticFallback,

  /// `__DSH_BOOT__` 的包清单 + 已知包名映射。
  bootGraph,

  /// `/dsh-go/v1/inventory` 的真实槽位占用表。
  bridge,
}

/// 官方 0.2.2-rc.5 的 `sidebar.panellist` 静态注册表。
///
/// `order` / `label` 见 `dsh-client-ui-plugin-manager/src/client/index.ts:167-173`
/// 与 `dsh-client-ui-schedule/src/client/index.ts:240-247`；label 取 zh 字典
/// （`plugin-manager/src/client/locales.ts:10`「插件」、
/// `schedule/src/client/task-manager-locales.ts:215`「自动化任务」）。
const List<SidebarPanelEntry> knownPanels = [
  SidebarPanelEntry(id: 'plugins', order: 0, label: '插件', source: 'static'),
  SidebarPanelEntry(id: 'schedules', order: 10, label: '自动化任务', source: 'static'),
];

/// 带面板的官方客户端包 → 面板 id。用于 Tier A（只有 boot 包清单时）推断。
/// 包名出处：两者的 `package.json` `name` 字段。
const Map<String, List<String>> _panelsByPackage = {
  '@deepseek-ai/dsh-client-ui-plugin-manager': ['plugins'],
  '@deepseek-ai/dsh-client-ui-schedule': ['schedules'],
};

/// Tier B 的解析：桥接占用表 → 面板入口（纯函数，便于单测）。
///
/// 优先用 `slots['sidebar.panellist']` 的 occupant（`cell` = 面板 id、
/// `order`、`label` 都由注册方声明）；槽位表缺失时退回 `packages[].panels`
/// （只有 id，order/label 取静态表）。
List<SidebarPanelEntry> panelsFromBridgeInventory(BridgeInventory bridge, {String locale = 'zh'}) {
  final entries = <String, SidebarPanelEntry>{};
  for (final occupant in bridge.slots?['sidebar.panellist'] ?? const <ClientSlotOccupant>[]) {
    final id = occupant.cell.isNotEmpty ? occupant.cell : occupant.package;
    if (id.isEmpty) continue;
    entries[id] = SidebarPanelEntry(
      id: id,
      order: occupant.order,
      label: occupant.label?.resolve(locale) ?? _staticLabel(id),
      source: 'bridge',
    );
  }
  for (final package in bridge.packages) {
    for (final panel in package.panels) {
      if (panel.isEmpty) continue;
      entries.putIfAbsent(
        panel,
        () => SidebarPanelEntry(
          id: panel,
          order: _staticOrder(panel),
          label: _staticLabel(panel),
          source: 'bridge',
        ),
      );
    }
  }
  return _sorted(entries.values.toList(growable: false));
}

/// Tier A 的解析：`__DSH_BOOT__.entries` 的包名 → 已知面板（纯函数）。
///
/// boot 图不带面板 id/order/label，只能按已知官方包名映射；遇到未知包
/// （自带浏览器半边的第三方插件）无法判断它有没有注册 `sidebar.panellist`，
/// 因此这里**不猜**，返回空表示「Tier A 判不出」。
List<SidebarPanelEntry> panelsFromBootGraph(WebBootGraph boot) {
  final entries = <SidebarPanelEntry>[];
  for (final package in boot.entries) {
    for (final id in _panelsByPackage[package.id] ?? const <String>[]) {
      entries.add(SidebarPanelEntry(id: id, order: _staticOrder(id), label: _staticLabel(id), source: 'boot'));
    }
  }
  return _sorted(entries);
}

class SidebarRegistry {
  SidebarRegistry(this._client, {this.locale = 'zh'});

  final DshClient _client;

  /// 解析 `LocalizedText` 用的语言 id。
  final String locale;

  /// 上一次 [listPanels] 实际用到的来源。
  SidebarPanelSource lastSource = SidebarPanelSource.none;

  /// 列出侧边栏面板入口。
  ///
  /// 顺序：桥接占用表 → boot 包清单 → 静态表。任何一步失败都静默降级，
  /// 不把「读不到面板表」变成侧边栏整体错误。
  Future<List<SidebarPanelEntry>> listPanels() async {
    final fromBridge = await _fromBridge();
    if (fromBridge != null && fromBridge.isNotEmpty) {
      lastSource = SidebarPanelSource.bridge;
      return _sorted(fromBridge);
    }
    final fromBoot = await _fromBoot();
    if (fromBoot != null && fromBoot.isNotEmpty) {
      lastSource = SidebarPanelSource.bootGraph;
      return _sorted(fromBoot);
    }
    lastSource = SidebarPanelSource.staticFallback;
    return knownPanels;
  }

  /// Tier B：桥接占用表。carrier 不支持读页面 / 桥接未安装时返回 null。
  Future<List<SidebarPanelEntry>?> _fromBridge() async {
    if (!_client.canReadWebBoot) return null;
    try {
      final bridge = await _client.readBridgeInventory();
      if (bridge == null) return null;
      return panelsFromBridgeInventory(bridge, locale: locale);
    } on Object {
      return null;
    }
  }

  /// Tier A：`__DSH_BOOT__.entries` 里的包名 → 已知面板。
  Future<List<SidebarPanelEntry>?> _fromBoot() async {
    if (!_client.canReadWebBoot) return null;
    try {
      final boot = await _client.readWebBoot();
      if (boot == null) return null;
      return panelsFromBootGraph(boot);
    } on Object {
      return null;
    }
  }

  /// 已加载的插件包清单（只读），UI 可用来区分「管道通了但面板没注册」。
  Future<List<PluginBundle>> listBundles() => guardApi(() => _client.listBundles());

  /// 侧边栏**下方**（footer 附近）注册的插件入口。
  ///
  /// 官方槽位是 `sidebar.footer.action`（`kind: list`、`scope: root`，
  /// 声明于 `dsh-client-ui-sidebar/src/client/contract/slots.ts:75-80`，
  /// 由 `SidebarRoot.tsx:468-471` 在 `sidebar.settings` 上方渲染，宽窄两态都给）。
  /// 注册项只有 `id` / `order` / 可选 `label`（可字符串或 thunk），见
  /// `slot-catalog.ts:4266-4317`；**没有** `panelId` 这个概念 —— 面板 id 是
  /// `sidebar.panellist` + `main` 槽的事。因此 [SidebarLowerEntry.panelId]
  /// 只在该入口的 id 同时出现在 [listPanels] 时才非空，否则是 `''`。
  ///
  /// 数据来源与 [listPanels] 相同的 1 → 2 → 3 降级：
  ///  1. `/dsh-go/v1/inventory` 的 `slots['sidebar.footer.action']`（真实注册表）；
  ///  2. `__DSH_BOOT__` 的包清单 → 已知包映射（见 [_lowerByPackage]）：
  ///     官方 `dsh-client-ui-cordis` 的 `cordis-panel`，以及本机第三方包
  ///     `dsh-fnos-panel` 的 `dsh-fnos-panel-access`（「注意事项」，
  ///     `dsh-fnos-panel/client.js:778-783`，`id: 'dsh-fnos-panel-access', order: 10`，
  ///     按钮文案写死在 `EntryButton` 的 `title`/文本里为 `注意事项`，见同文件 `:744-761`）；
  ///  3. 静态兜底：只有官方 `cordis-panel` 一项。
  ///
  /// 注意 bridge 的 occupied 名单里 footer 的 `cell` 是**注册 id**，不是面板 id。
  Future<List<SidebarLowerEntry>> listLowerEntries() async {
    final fromBridge = await _lowerFromBridge();
    if (fromBridge != null && fromBridge.isNotEmpty) {
      lastLowerSource = SidebarLowerSource.bridge;
      return _sortedLower(fromBridge);
    }
    final fromBoot = await _lowerFromBoot();
    if (fromBoot != null && fromBoot.isNotEmpty) {
      lastLowerSource = SidebarLowerSource.bootGraph;
      return _sortedLower(fromBoot);
    }
    lastLowerSource = SidebarLowerSource.staticFallback;
    return _sortedLower(knownLowerEntries);
  }

  /// 上一次 [listLowerEntries] 实际用到的来源。
  SidebarLowerSource lastLowerSource = SidebarLowerSource.none;

  Future<List<SidebarLowerEntry>?> _lowerFromBridge() async {
    if (!_client.canReadWebBoot) return null;
    try {
      final bridge = await _client.readBridgeInventory();
      if (bridge == null) return null;
      final panelIds = {
        for (final occupant in bridge.slots?['sidebar.panellist'] ?? const <ClientSlotOccupant>[]) occupant.cell,
      };
      return lowerEntriesFromBridgeInventory(bridge, panelIds: panelIds, locale: locale);
    } on Object {
      return null;
    }
  }

  Future<List<SidebarLowerEntry>?> _lowerFromBoot() async {
    if (!_client.canReadWebBoot) return null;
    try {
      final boot = await _client.readWebBoot();
      if (boot == null) return null;
      return lowerEntriesFromBootGraph(boot);
    } on Object {
      return null;
    }
  }
}

/// 侧边栏下方（`sidebar.footer.action`）的一个插件入口。
class SidebarLowerEntry {
  const SidebarLowerEntry({required this.id, required this.label, this.panelId = '', this.order = 0, this.source = ''});

  /// 槽位注册 id（`slots.register({name:'sidebar.footer.action', id: ...})`）。
  final String id;

  /// 展示文案；官方注册项多数不声明 `label`（自带 UI），此时退回 [id]。
  final String label;

  /// 若该入口同时注册了 `main` / `sidebar.panellist` 面板，则是那个面板 id；
  /// 否则为 `''`（只有弹层，没有可切换的中央面板——「注意事项」就是这种）。
  final String panelId;

  /// 槽位里的 `order`（升序）。
  final int order;

  /// 这条记录的来源：`bridge` / `boot` / `static`。
  final String source;

  @override
  String toString() => 'SidebarLowerEntry($id, "$label", panel=${panelId.isEmpty ? '-' : panelId}, $source)';
}

/// 下方入口的来源（与 [SidebarPanelSource] 同构）。
enum SidebarLowerSource { none, staticFallback, bootGraph, bridge }

/// 静态兜底：官方 `sidebar.footer.action` 的唯一注册项。
///
/// `dsh-client-ui-cordis/src/client/index.ts:86-89` 注册 `id: 'cordis-panel'`；
/// 它的按钮文案来自自己的字典 `panel.trigger`（zh「Cordis Plugin」，见
/// `dsh-client-ui-cordis/src/client/locales.ts:26`），不是槽位 label。
const List<SidebarLowerEntry> knownLowerEntries = [
  SidebarLowerEntry(id: 'cordis-panel', label: 'Cordis Plugin', order: 0, source: 'static'),
];

/// 带 `sidebar.footer.action` 注册项的包 → 已知入口（Tier A 用）。
///
/// * 官方：`dsh-client-ui-cordis` → `cordis-panel`；
/// * 本机：`dsh-fnos-panel` → `dsh-fnos-panel-access`（「注意事项」，
///   见 `~/profiles/web/node_modules/dsh-fnos-panel/client.js:744-783`）。
const Map<String, List<SidebarLowerEntry>> _lowerByPackage = {
  '@deepseek-ai/dsh-client-ui-cordis': [
    SidebarLowerEntry(id: 'cordis-panel', label: 'Cordis Plugin', order: 0, source: 'boot'),
  ],
  'dsh-fnos-panel': [
    SidebarLowerEntry(id: 'dsh-fnos-panel-access', label: '注意事项', order: 10, source: 'boot'),
  ],
};

/// Tier B 解析：`slots['sidebar.footer.action']` → 入口（纯函数）。
///
/// [panelIds] 是同一份 inventory 里 `sidebar.panellist` 的 cell 集合，用来判断
/// 该入口是否也对应一个可切换的中央面板。
List<SidebarLowerEntry> lowerEntriesFromBridgeInventory(
  BridgeInventory bridge, {
  Set<String> panelIds = const <String>{},
  String locale = 'zh',
}) {
  final entries = <SidebarLowerEntry>[];
  final seen = <String>{};
  for (final occupant in bridge.slots?['sidebar.footer.action'] ?? const <ClientSlotOccupant>[]) {
    final id = occupant.cell.isNotEmpty ? occupant.cell : occupant.package;
    if (id.isEmpty || !seen.add(id)) continue;
    entries.add(
      SidebarLowerEntry(
        id: id,
        label: occupant.label?.resolve(locale) ?? _lowerStaticLabel(id) ?? id,
        panelId: panelIds.contains(id) ? id : '',
        order: occupant.order,
        source: 'bridge',
      ),
    );
  }
  return _sortedLower(entries);
}

/// Tier A 解析：`__DSH_BOOT__.entries` 的包名 → 已知下方入口（纯函数）。
///
/// boot 图不带槽位/order/label，只能按已知包名映射；未知的第三方包**不猜**。
List<SidebarLowerEntry> lowerEntriesFromBootGraph(WebBootGraph boot) {
  final entries = <SidebarLowerEntry>[];
  final seen = <String>{};
  for (final package in boot.entries) {
    for (final entry in _lowerByPackage[package.id] ?? const <SidebarLowerEntry>[]) {
      if (seen.add(entry.id)) entries.add(entry);
    }
  }
  return entries;
}

/// 面板 id → 该面板在官方 UI 里可能出现过的**全部** `aria-label` 文案。
///
/// ## F2（0.1.5 真机反馈）：为什么「装了也打不开」
///
/// 1. **文案跟着官方 UI 的语言走。** 官方面板行是
///    `<button aria-label={label}>`（`SidebarRoot.tsx:83-85`），`label` 由注册方
///    的 `label: () => t('nav')` / `t('tab.label')` 解析。我们此前只按中文文案
///    匹配，Web UI 一旦是英文 / 日文，`aria-label` 就变成 `Plugin Market` /
///    `Memory System`，`=== '插件市场'` 必然匹配不上 → 脚本返回 false。
///    文案出处：
///    * `dshmarket/client/client.js:226` zh `插件市场`、`:1231` en `Plugin Market`、
///      `:2235` ja `プラグインマーケット`（`label: () => t('nav')`）；
///    * `dsh-mnemon/lib/client.js` 的 `tab.label`：zh `记忆系统`、en `Memory System`、
///      ja `メモリシステム`（`label: () => t('tab.label')`）；
///    * `dsh-client-ui-plugin-manager/src/client/locales.ts:10` zh `插件` / `:310` en `Plugins`；
///    * `dsh-client-ui-schedule/src/client/task-manager-locales.ts:49` en
///      `Automation tasks` / `:215` zh `自动化任务`。
/// 2. **`dsh-market` 的侧栏行默认不在 DOM 里。** `createSidebarEntry`
///    （`dshmarket/client/client.js:25294-25320`）的 `decide()`：
///    `gate.setVisible(enabled || !chosen && !otherSeat())` —— 只有「用户自己在
///    市场设置里打开过」**或**「这是进市场的唯一入口」时才注册 `sidebar.panellist`。
///    本机 Plugins 页有「插件市场」页签（`plugins.tab`），`otherSeat()` 为 true，
///    所以默认 `gate.visible() === false` → 那一行根本不存在。
///    但它有稳定的 id 锚点：页签是 `[role="tab"][id$="-dsh-market"]`
///    （`client.js:5924,5942-5946` 的 `MARKET_TAB_ID` + `findMarketTab`）。
/// 3. **`mnemon` 可以切成 `builtin` 显示模式。** `lib/client.js` 的
///    `displayMode` 为 `builtin` 时它注册的是 `conversation.view` 页签，不再注册
///    `sidebar.panellist`，侧栏里没有那一行（它自己的侧栏入口按钮带
///    `data-dsh-plugin="dsh-mnemon"` / `data-dsh-part="sidebar-entry"`）。
///
/// 因此脚本按「多语言文案 → 面板 id 专属锚点 → 「更多」菜单」多级降级，
/// 每一级都只做 DOM 点击（官方没有全局 `selectPanel`，见 [buildPanelOpenScript]）。
const Map<String, List<String>> kPanelLabelAliases = <String, List<String>>{
  'plugins': <String>['插件', 'Plugins', 'プラグイン'],
  'dsh-market': <String>['插件市场', 'Plugin Market', 'プラグインマーケット'],
  'schedules': <String>['自动化任务', 'Automation tasks', '自動化タスク'],
  'mnemon': <String>['记忆系统', 'Memory System', 'メモリシステム'],
};

/// 面板 id → 一段可在 WebView 里执行的 JS，等价于用户点了那个侧边栏面板按钮。
///
/// **官方没有一个「从页面全局调 selectPanel」的入口。** 查证：
/// * `ctx.layout.selectPanel(id)` 是 Cordis 服务面（`dsh-client-ui-layout/src/client/service.ts:32-36`，
///   实现 `:72-78`），只通过 `ctx.reflect.provide('layout', ...)`
///   （同文件 `index.ts:191`）暴露给**插件上下文**，不挂到 `window` / `globalThis`；
/// * 全仓库的页面级全局只有 `__DSH_BOOT__`、`__DSH_BOOT_READY__`、`__DSH_TRANSPORT__`、
///   `__ModuleLoader__`、`__DSH_HOST_PATHS__` 等配置/启动项，没有一个持有 layout；
/// * 侧边栏面板行本身是一个 `<button aria-label={label}>`（`SidebarRoot.tsx:76-96`），
///   包在 `<nav aria-label={t('panels.label')}>`（`panelList`）里 —— 这是唯一稳定的
///   DOM 锚点。折叠态下先用 `[data-sidebar-opener]`（`HeaderLeadingControls.tsx:36`）
///   或 `[data-sidebar-toggle]`（`SidebarRoot.tsx:287`）展开。
///
/// ## 降级顺序（F2）
///
/// 1. **先在现成的 DOM 里按文案找**（文案集合见 [kPanelLabelAliases]，含中/英/日）。
///    找到就点，**不去碰折叠开关** —— 少一次 `toggleSidebar()` 的副作用。
/// 2. 找不到才点一次 `[data-sidebar-opener]` / `[data-sidebar-toggle]` 把官方侧栏
///    （被我们的 CSS 藏起来了，但 DOM 在）展开成 wide 态，再找一次。
/// 3. 还找不到就按面板 id 走专属锚点：
///    * `dsh-market` → 先点「插件」行，再点 `[role="tab"][id$="-dsh-market"]`
///      （官方自己的 `findMarketTab` 就是这个选择器）；
///    * `mnemon` → 找 `[data-dsh-plugin="dsh-mnemon"][data-dsh-part="sidebar-entry"]`。
/// 4. 最后一招：「更多」菜单（`button[aria-haspopup="menu"]`）里的
///    `[role="menuitem"]` 按文本包含匹配。
///
/// 全链失败返回 `false`，调用方据此提示「未能打开，请确认已安装并启用」。
String buildPanelOpenScript(String panelId, {String? label, String locale = 'zh'}) {
  final resolved = label ?? _panelLabel(panelId, locale) ?? panelId;
  final aliases = <String>{
    resolved,
    ...?kPanelLabelAliases[panelId],
  }.toList(growable: false);
  final idJson = _jsString(panelId);
  final labelsJson = jsonEncode(aliases);
  return '''
(function () {
  var panelId = $idJson;
  var labels = $labelsJson;
  var doc = document;

  function matches(el) {
    var name = el.getAttribute('aria-label');
    if (name === null) return false;
    for (var i = 0; i < labels.length; i++) {
      if (name === labels[i]) return true;
    }
    return false;
  }

  // 面板导航行（官方 nav.panelList 里的 button[aria-label]）。
  function findRow() {
    var navs = doc.querySelectorAll('nav');
    for (var i = 0; i < navs.length; i++) {
      var buttons = navs[i].querySelectorAll('button');
      for (var j = 0; j < buttons.length; j++) {
        if (matches(buttons[j])) return buttons[j];
      }
    }
    var all = doc.querySelectorAll('button[aria-label]');
    for (var k = 0; k < all.length; k++) {
      if (matches(all[k]) && !all[k].hasAttribute('data-sidebar-opener')) return all[k];
    }
    return null;
  }

  function clickByLabels() {
    var row = findRow();
    if (row === null) return false;
    row.click();
    return true;
  }

  // 1) 现成 DOM。
  if (clickByLabels()) return true;

  // 2) 展开官方侧栏（被 CSS 藏着，但 DOM 在）后重试一次。
  var opener = doc.querySelector('[data-sidebar-opener]') || doc.querySelector('[data-sidebar-toggle]');
  if (opener) {
    opener.click();
    if (clickByLabels()) return true;
  }

  // 3) 面板 id 专属锚点。
  if (panelId === 'dsh-market') {
    // 官方 findMarketTab：`[role="tab"][id\$="-dsh-market"]`（client.js:5943）。
    var pluginRow = null;
    var navs2 = doc.querySelectorAll('nav');
    for (var n = 0; n < navs2.length && pluginRow === null; n++) {
      var buttons2 = navs2[n].querySelectorAll('button');
      for (var p = 0; p < buttons2.length; p++) {
        var name2 = buttons2[p].getAttribute('aria-label');
        if (name2 === '插件' || name2 === 'Plugins' || name2 === 'プラグイン') { pluginRow = buttons2[p]; break; }
      }
    }
    if (pluginRow) pluginRow.click();
    var tab = doc.querySelector('[role="tab"][id\$="-dsh-market"]');
    if (tab) { tab.click(); return true; }
  }

  if (panelId === 'mnemon') {
    var entry = doc.querySelector('[data-dsh-plugin="dsh-mnemon"][data-dsh-part="sidebar-entry"]')
      || doc.querySelector('[data-dsh-mnemon-entry]');
    if (entry) { entry.click(); return true; }
  }

  // 4) 「更多」菜单。
  var more = doc.querySelector('button[aria-haspopup="menu"]');
  if (more) {
    more.click();
    var items = doc.querySelectorAll('[role="menuitem"]');
    for (var m = 0; m < items.length; m++) {
      var text = (items[m].textContent || '').trim();
      for (var q = 0; q < labels.length; q++) {
        if (text === labels[q] || text.indexOf(labels[q]) >= 0) { items[m].click(); return true; }
      }
    }
  }
  return false;
})();
''';
}

/// 本层是否支持「直接用 JS 打开某个面板」。
///
/// 恒为 `true`，但走的是 DOM 点击而不是 `ctx.layout.selectPanel`（原因见
/// [buildPanelOpenScript]）。B 组可以把 `false` 返回值当成「需要退化」的信号。
const bool supportsPanelOpenScript = true;

/// 面板 id → 已知展示文案（[knownPanels]，未知 id 返回 null）。
String? _panelLabel(String panelId, String locale) {
  final entry = knownPanels.where((e) => e.id == panelId).firstOrNull;
  if (entry == null) return null;
  if (locale == 'en') {
    return switch (panelId) { 'plugins' => 'Plugins', 'schedules' => 'Schedules', _ => entry.label };
  }
  return entry.label;
}

String? _lowerStaticLabel(String id) => knownLowerEntries.where((e) => e.id == id).firstOrNull?.label;

List<SidebarLowerEntry> _sortedLower(List<SidebarLowerEntry> entries) {
  final sorted = [...entries]..sort((a, b) => a.order.compareTo(b.order));
  return sorted;
}

/// JSON 字符串字面量（含引号），用于内嵌进 JS。
String _jsString(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');
  return '"$escaped"';
}

List<SidebarPanelEntry> _sorted(List<SidebarPanelEntry> entries) {
  final sorted = [...entries]..sort((a, b) => a.order.compareTo(b.order));
  return sorted;
}

int _staticOrder(String id) => knownPanels.where((e) => e.id == id).firstOrNull?.order ?? 1000;

String _staticLabel(String id) => knownPanels.where((e) => e.id == id).firstOrNull?.label ?? id;
