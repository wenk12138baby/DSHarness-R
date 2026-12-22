/// 官方面板的「视觉欺骗」桥：把官方设置面板借来当原生设置二级页用。
///
/// ## 为什么要骗
///
/// 官方设置面板的每一行（通用设置 / 模型 / Agent 预设 / 内置插件 / 账号）都是
/// 官方 web 里**已经实现好**的表单，App 侧重写一遍既费时又永远追不上官方。
/// 用户决策：**不重写，直接把官方面板打开、藏掉它的导航栏和标题栏，再盖一层原生
/// 页头**，视觉上就是一个原生二级页。
///
/// ## 为什么它不受「隐藏侧边栏」CSS 影响
///
/// 面板是 `createPortal` 到 `document.body` 的
/// （`dsh-client-ui-settings-general/src/client/SettingsRoot.tsx:70`），
/// 挂在 `#root` **之外**；而 `shell_injection.dart` 的
/// `[class*="sidebarCol"] { display:none }` 只作用在 `#root` 内的三栏骨架上，
/// 所以面板本身完整可见 —— 这正是本方案成立的前提。
///
/// ## 四件事（每条 JS 都注明官方源码出处）
///
/// 1. **打开**：点侧栏底部的设置触发按钮（`SettingsRoot.tsx:234-241`，
///    `onClick={() => { actions.open() }}`）；
/// 2. **直达分区**：面板打开后点 `nav [class*="navCell"]`
///    （`SettingsRoot.tsx:81-97`，`onClick={() => { onSelect(row.id) }}`；
///    `shell-store.ts:22` 的 `select` 只改 `activeId`，不重挂面板）；
/// 3. **藏顶部**：注入 `__dshr_settings_focus__` 样式，让 `title / header / nav`
///    三个 grid 席位塌缩，`options` 自然吃到整屏（`SettingsRoot.module.css`
///    `.panel` 的 grid-area 定义）；
/// 4. **隐藏而非关闭**：官方 `close()` 会顺手把 `activeId` 清成 `undefined`
///    （`shell-store.ts:21`：`close: (d) => { d.open = false; d.activeId = undefined }`），
///    下次进来得从第一个分区重建。所以返回一级页时**不 close**，只
///    `visibility:hidden` 把 portal 根藏起来，状态全保留；再点别的分区只
///    `select(id)`，零重载。
///
/// ## 为什么分区只能按 label 点
///
/// 官方把 `openSection(id)` / `select(id)` 关在 Cordis 插件上下文里
/// （`layout/src/client/service.ts:72-78` + `index.ts:191` 的
/// `ctx.reflect.provide('layout', ...)`），**不挂 `window`**；DOM 上唯一的稳定
/// 锚点就是 navCell 里的 `.navLabel` 文本。所以 App 侧维护「分区 id ↔ 官方
/// 当前语言 label」的映射（[kOfficialSettingsSections]，label 取自各包
/// `locales.ts` 的 zh 文案），第三方分区则用面板里读回来的 label 当身份。
///
/// ## JS channel
///
/// [kSettingsChannelName] 只用来把分区清单 `postMessage` 回 Dart，
/// **不拦截任何点击**（U7 的教训：注入点击改写会把官方按钮点死）。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/sidebar_registry.dart' show kPanelLabelAliases;
import '../theme/dsw_icons.dart';
import '../chat/shell_injection.dart'
    show buildHideSidebarJs, dshrHideSidebarSuspended, kRemoveHideSidebarJs;
import '../theme/dsw_tokens.dart';
import 'app_connection.dart' show connectionStateProvider;
import 'diag.dart';
import 'dsw_context.dart';

// ───────────────────────────────────────────────────────────────────────────
// 常量
// ───────────────────────────────────────────────────────────────────────────

/// JS → Dart 上报分区清单的 channel 名（`kSettingsChannelName` 定义在 chat 层
/// —— channel 由 `DshChatWebView` 注册；这里转出，调用方与测试统一从本文件取）。
export '../chat/dsh_webview.dart' show kSettingsChannelName;

/// 「藏掉官方设置面板顶部」那条可切换样式的 `<style id>`。
const String kSettingsFocusStyleId = '__dshr_settings_focus__';

/// 「读取分区清单时先把面板藏起来」用的临时样式 `<style id>`。
const String kSettingsProbeStyleId = '__dshr_settings_probe__';

/// 官方设置场景下，原生页头盖住的那 56dp。
///
/// 与 [kOfficialSettingsHeaderHeight] 同源：面板 `options` 用 `padding-top`
/// 让开这一段，官方内容才不会钻到原生页头下面。
const double kOfficialSettingsHeaderHeight = 56;

/// 页头标题字号（设计语言 §3：页头 17/600）。
const double kOfficialSettingsTitleSize = 17;

/// 读取 navCell 的重试间隔（规格：300ms × 最多 10 次）。
const Duration kOfficialSectionsPollInterval = Duration(milliseconds: 300);

/// 读取 navCell 的最多尝试次数。
const int kOfficialSectionsPollAttempts = 10;

/// 聊天页没准备好时的统一提示（一级页点官方分区 / 第三方插件页取清单都用它）。
const String kOfficialSettingsNotReadyMessage = '聊天页还没准备好，暂时无法打开官方设置页';

/// 打开官方面板失败时的提示（笼统版，保留给不支持细分原因的调用点）。
const String kOfficialSettingsOpenFailedMessage = '官方设置面板未能打开，请稍后重试';

/// F5：按失败原因分出来的标题 / 说明文案。
///
/// 真机反馈「所有提示都是同一句『未能打开』」—— 用户没法判断是自己点早了、
/// 还是这台主机真的没有这个设置项。这里按 [OfficialSettingsOpenFailure] 分开写。
const String kOfficialSettingsNoTriggerTitle = '未能打开设置';
const String kOfficialSettingsNoTriggerMessage = '聊天页尚未就绪，请稍后重试';

const String kOfficialSettingsPanelNotMountedTitle = '未能打开设置';
const String kOfficialSettingsPanelNotMountedMessage = '设置面板没有打开，请返回聊天页后重试';

const String kOfficialSettingsSectionMissingTitle = '当前主机未提供该设置项';
const String kOfficialSettingsSectionMissingMessage = '这台主机没有启用该设置分区，可到「第三方插件」查看已安装的插件。';

/// 「聊天页就绪」超时（F5：等 3s 仍未就绪）的提示。
const String kOfficialSettingsNotReadyTitle = '未能打开设置';
const String kOfficialSettingsNotReadySheetMessage = '聊天页尚未就绪，请稍后重试';

/// 把 [OfficialSettingsOpenFailure] 翻成「标题 + 说明」。
({String title, String message}) officialSettingsFailureNotice(
  OfficialSettingsOpenFailure failure,
) => switch (failure) {
  OfficialSettingsOpenFailure.noTriggerButton => (
    title: kOfficialSettingsNoTriggerTitle,
    message: kOfficialSettingsNoTriggerMessage,
  ),
  OfficialSettingsOpenFailure.panelNotMounted => (
    title: kOfficialSettingsPanelNotMountedTitle,
    message: kOfficialSettingsPanelNotMountedMessage,
  ),
  OfficialSettingsOpenFailure.sectionNotFound => (
    title: kOfficialSettingsSectionMissingTitle,
    message: kOfficialSettingsSectionMissingMessage,
  ),
};

// ───────────────────────────────────────────────────────────────────────────
// 官方面板的分区表（label 取自各包 locales.ts 的 zh 文案）
// ───────────────────────────────────────────────────────────────────────────

/// 官方五个固定分区的 id / label / order。
///
/// 出处：
/// - `general` → `dsh-client-ui-settings-general/src/client/index.ts:267-274`
///   （`id: 'general', order: 0, label: () => t('general.nav')`，
///   `locales.ts:53` `'general.nav': '通用设置'`）；
/// - `models` → `dsh-client-ui-settings-models/src/client/index.ts:137-143`
///   （`order: 10`，`locales.ts` 的 `nav: '模型'`）；
/// - `plugins` → `dsh-client-ui-settings-plugins/src/client/index.ts:77-85`
///   （`order: 15`，`locales.ts` 的 `nav: '内置插件'`）；
/// - `agent-presets` → `dsh-client-ui-agent-preset/src/client/index.ts:284-290`
///   （`order: 20`，locales 的 `nav: 'Agent 预设'`）；
/// - `account` → `dsh-client-ui-settings-account/src/client/index.ts:323`
///   （`order: -10`，`locales.ts` 的 `nav: '账号与余额'`，且**只在已存凭据时注册**，
///   所以它可能根本不在 navCell 里 —— 过滤时按 label 排除即可，不做存在性假设）。
const List<OfficialSectionEntry> kOfficialSettingsSections = <OfficialSectionEntry>[
  OfficialSectionEntry(id: 'general', label: '通用设置', order: 0),
  OfficialSectionEntry(id: 'models', label: '模型', order: 10),
  OfficialSectionEntry(id: 'plugins', label: '内置插件', order: 15),
  OfficialSectionEntry(id: 'agent-presets', label: 'Agent 预设', order: 20),
  OfficialSectionEntry(id: 'account', label: '账号与余额', order: -10),
];

/// 官方分区的**已知 label 全集**（中 / 英 / 日）。
///
/// 除了 [kOfficialSettingsSections] 的 zh 文案，还并上
/// [kPanelLabelAliases]（`lib/api/sidebar_registry.dart:388`）：那份表里是官方
/// 侧栏面板的中 / 英 / 日 label（插件 / Plugins / プラグイン 等）。两个来源合起来
/// 排除，才算「剩下的一定是第三方」。
final Set<String> kOfficialSettingsLabels = <String>{
  for (final OfficialSectionEntry s in kOfficialSettingsSections) s.label,
  // 官方 locales 的 en / ja 文案（同上各包 locales.ts）。
  'General', 'Models', 'Built-in plugins', 'Agent presets', 'Account',
  '一般', 'モデル', '組み込みプラグイン', 'エージェントプリセット', 'アカウント',
  // 官方侧栏面板 label（含第三方市场的官方固定面板）。
  for (final List<String> aliases in kPanelLabelAliases.values) ...aliases,
};

// ───────────────────────────────────────────────────────────────────────────
// JS（每条都注明官方源码出处）
// ───────────────────────────────────────────────────────────────────────────

/// 打开官方面板：点**侧栏底部**的设置触发按钮。
///
/// 官方源码（`SettingsRoot.tsx:232-242`）：
/// ```tsx
/// <button type="button" className={clsx(css.trigger, !wide && css.rail)}
///   aria-label={t('trigger')} aria-keyshortcuts={shortcut?.aria}
///   aria-haspopup="dialog" aria-expanded={open}
///   onClick={() => { actions.open() }}>
/// ```
///
/// ## F5 根因（0.1.9 真机反馈）：`aria-haspopup="dialog"` **不唯一**
///
/// 旧选择器是 `button[aria-haspopup="dialog"][aria-expanded]`。
/// 这个属性组合在官方 web 里至少有 12 处（ApprovalWarning / StatsPills /
/// TurnUsagePanel / ContextMeter / PluginManagerPage / PickerPopover /
/// TaskEditorFields ×2 / **SubagentHeaderLineage.tsx:732** / FileNavigator /
/// FontNotice / SettingsRoot:239）。我们只把侧栏列 `display:none` 了，
/// 聊天页里那些按钮仍在 DOM 里、并且**排在前面**；`document.querySelector`
/// 取第一个 → 点到的是聊天页的**子智能体按钮**。
///
/// 这就是用户报的「设置页点通用设置，结果弹出了子智能体列表」。
///
/// ## 唯一锚点
///
/// `aria-keyshortcuts`（`:238`，值来自 `shortcut?.aria`）是设置触发按钮**独有**的，
/// 另外 11 处都没有。选择器按优先级：
///
/// 1. `button[aria-haspopup="dialog"][aria-keyshortcuts]` —— 首选，唯一；
/// 2. `[class*="settingsArea"] button[aria-haspopup="dialog"]` —— 侧栏 foot 容器
///    （`SidebarRoot.tsx:472` 的 `.settingsArea`）内兜底；
/// 3. `[class*="triggerRow"] button` —— 再兜一层（旧版行名）。
///
/// **绝不**使用不带限定的 `[aria-haspopup="dialog"]`（那正是误点的来源）。
///
/// ## 按钮可能被 `display:none` 藏起来
///
/// 侧栏列是 `display:none`（`shell_injection.dart`）。Chromium 里对
/// `display:none` 子树上的元素 `.click()` **仍会派发**合成事件，
/// 但为了让「按钮尺寸为 0」这种事不影响 React 的命中判定，这里仍然先临时把
/// 祖先链上的 `display:none` 内联改成可见、并把侧栏根设成
/// `position:absolute; opacity:0; pointer-events:none`（对用户不可见、不可点），
/// 点完在 `finally` 里逐层还原内联样式。
///
/// 返回值：1 = 点了 / 本来就开着，0 = 页面上找不到触发按钮。
/// **点完是否真的开了**由 Dart 侧用 [kSettingsPanelProbeJs] 校验（[open]）。
/// 打开面板：派发官方 settings.open 快捷键的合成键盘事件。
///
/// 为什么不再点按钮：真机日志证明手机上官方**没有独立设置按钮**——
/// `settings.launcher` 被账号菜单占用（dsh-client-ui-settings-account/index.ts:314），
/// 设置入口藏在账号菜单的「设置」菜单项里。我们的 `triggerRow button` 命中的是
/// 账号菜单按钮（aria-haspopup=menu），点它只弹菜单，面板永不出现。
///
/// 改用快捷键：官方 `settings.open` 绑定 `code:'Comma' + modifiers:['primary','alt']`
/// （dsh-client-ui-settings-general/index.ts:219-220）；分发器 dsh-client-shortcuts/dom.ts:64-93
/// 只读 code/ctrl/alt 等字段，**不检查 isTrusted**，所以合成事件同样生效。
/// 这样完全绕开「找按钮 / 隐藏侧栏 / display:none 点击」这一整串坑。
/// 打开设置第一步：点账号菜单 trigger。
///
/// 为什么放弃快捷键：真机日志证明安卓 WebView 被判为 `web:linux`，而官方
/// `settings.open` 的默认绑定只有 web:macos / web:windows（`index.ts:215-221`），
/// linux 下 binding=null、命令不注册，合成按键被静默丢弃。
///
/// 手机上的真实入口是账号菜单：trigger 按钮 `aria-label=t('menu')` +
/// `aria-haspopup="menu"`（`AccountMenu.tsx:64-66`），点开后菜单项
/// id='settings' / label=t('settings')（`AccountMenu.tsx:74-82`）调 `openSettings()`。
/// 之前失败是因为只点了 trigger、没走第二步。
const String kSettingsOpenStep1DrawerJs = r'''
(function () {
  var panelBefore = document.querySelector('[data-shortcut-modal="settings"]') !== null;
  if (panelBefore) return 'already-open';
  var sc = document.querySelector('[class*="sidebarCol"]');
  if (sc !== null && !sc.hasAttribute('inert')) return 'drawer-already-open';
  var lead = document.querySelector('[data-shell-leading]');
  if (lead === null) return 'no-leading-seat';
  var toggle = lead.querySelector('button[aria-label="\u6253\u5f00\u4fa7\u8fb9\u680f"]');
  if (toggle === null) toggle = lead.querySelector('button');
  if (toggle === null) return 'no-drawer-toggle';
  var r = toggle.getBoundingClientRect();
  var lb = toggle.getAttribute('aria-label') || '';
  toggle.click();
  return 'toggled rect=' + Math.round(r.width) + 'x' + Math.round(r.height)
       + ' label=' + lb;
})()
''';

const String kSettingsOpenMenuJs = r'''
(function () {
  var panelBefore = document.querySelector('[data-shortcut-modal="settings"]') !== null;
  if (panelBefore) return 'already-open';
  var trigger = document.querySelector('button[aria-label="\u8d26\u53f7\u83dc\u5355"]');
  if (trigger === null) {
    var scopes = ['[class*="triggerRow"]', '[class*="settingsArea"]'];
    for (var i = 0; i < scopes.length && trigger === null; i++) {
      var all = document.querySelectorAll(scopes[i] + ' button[aria-haspopup="menu"]');
      if (all.length > 0) trigger = all[0];
    }
  }
  if (trigger === null) return 'no-trigger';
  var lb = trigger.getAttribute('aria-label') || '';
  var r = trigger.getBoundingClientRect();
  trigger.click();
  return 'clicked label=' + lb
       + ' rect=' + Math.round(r.width) + 'x' + Math.round(r.height);
})()
''';

/// 打开设置第二步：点账号菜单里的「设置」菜单项。
///
/// 菜单 portal 到 body（`AccountMenu.tsx:63` 的 `portal` prop），菜单项带
/// `role="menuitem"`；文案是 `t('settings')`（中文「设置」）。点它触发
/// `onSelect('settings') → openSettings()`（`AccountMenu.tsx:78-82`）。
const String kSettingsClickMenuItemJs = r'''
(function () {
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel !== null) return 'panel-already';
  var items = document.querySelectorAll('[role="menuitem"]');
  var menus = document.querySelectorAll('[role="menu"]');
  if (items.length === 0) return 'no-menuitem menus=' + menus.length;
  var texts = [];
  for (var i = 0; i < items.length; i++) {
    var text = (items[i].textContent || '').trim();
    texts.push(text);
    if (text === '设置' || text === 'Settings' || text === '設定') {
      items[i].click();
      return 'clicked-setting texts=' + texts.join('|');
    }
  }
  return 'no-setting-item texts=' + texts.join('|');
})()
''';

/// 面板是否已挂到 DOM：1 = 在，0 = 不在。
///
/// 官方把面板 `createPortal(..., document.body)`（`SettingsRoot.tsx:70`），
/// 面板根节点带 `data-shortcut-modal="settings"`
/// （`SettingsRoot.tsx:73`），这是全仓唯一的稳定面板锚点。
const String kSettingsPanelProbeJs = r'''
(function () {
  return document.querySelector('[data-shortcut-modal="settings"]') === null ? 0 : 1;
})()
''';

/// 按 label 点某个分区：`nav [class*="navCell"]` 里 `.navLabel` 文本匹配。
///
/// 官方源码（`SettingsRoot.tsx:81-97`）：
/// ```tsx
/// <button className={clsx(css.navCell, row.id === active && css.active)}
///   onClick={() => { onSelect(row.id) }}>
///   <span className={css.navIcon}>…</span>
///   <span className={css.navLabel}>{row.label}</span>
/// </button>
/// ```
/// 类名是 CSS Modules，哈希前缀会变，所以用「包含子串」选择器
/// （与 `shell_injection.dart` 同一约定）。`__DSHR_LABEL__` 是 JSON 字面量。
///
/// 返回值（F5 起是**三态**，用来区分「面板没打开」和「分区没找到」）：
///
/// | 值 | 含义 | 用户该看到的话 |
/// | --- | --- | --- |
/// | `1` | 点到了 | — |
/// | `0` | 面板根本不在 DOM 里 | 「聊天页还没准备好」/「面板未能打开」 |
/// | `2` | 面板在，但没有这个 label 的 navCell | 「当前主机未提供该设置项」 |
///
/// 旧版把两种失败都返回 `0`，上层只能笼统提示「未能打开」，真机上分不清是
/// WebView 没就绪还是这个分区不存在 —— 正是 F5 反馈的「所有提示都是同一句」。
const String kSettingsSelectJsTemplate = r'''
(function () {
  var label = __DSHR_LABEL__;
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel === null) return 0;
  var cells = panel.querySelectorAll('nav [class*="navCell"]');
  for (var i = 0; i < cells.length; i++) {
    var node = cells[i].querySelector('[class*="navLabel"]');
    var text = node === null ? '' : (node.textContent || '').trim();
    if (text === label) { cells[i].click(); return 1; }
  }
  return 2;
})()
''';

/// [kSettingsSelectJsTemplate] 的三个返回码（与 JS 里的字面量一一对应）。
const int kSettingsSelectNotMounted = 0;
const int kSettingsSelectClicked = 1;
const int kSettingsSelectLabelMissing = 2;

/// 读分区清单并 `postMessage` 回 Dart（同时把 JSON 当返回值，测试好断言）。
///
/// 结构来自官方 `settings.section` 列表槽（`SettingsRoot.tsx:81-97` 的
/// `rows.map(...)`；`shell-store.ts` 里 `select` 只改 `activeId`）。
/// 返回 `{labels: [...], active: '...'}`；`aria-current="true"` 是官方的选中标记
/// （`SettingsRoot.tsx:87`）。
const String kSettingsReportSectionsJs = r'''
(function () {
  var out = { labels: [], active: '' };
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel !== null) {
    var cells = panel.querySelectorAll('nav [class*="navCell"]');
    for (var i = 0; i < cells.length; i++) {
      var node = cells[i].querySelector('[class*="navLabel"]');
      var text = node === null ? '' : (node.textContent || '').trim();
      if (text === '') continue;
      out.labels.push(text);
      if (cells[i].getAttribute('aria-current') === 'true') out.active = text;
    }
  }
  var payload = JSON.stringify(out);
  if (window.dshrSettingsChannel && window.dshrSettingsChannel.postMessage) {
    window.dshrSettingsChannel.postMessage(payload);
  }
  return payload;
})()
''';

/// 退出官方设置场景时清理 WebView 里的**所有**官方浮层（F5 补充兜底）。
///
/// ## 为什么需要一层独立兜底
///
/// 修好 [kSettingsOpenJs] 的选择器之后，「点设置却弹出子智能体列表」不会再发生；
/// 但如果**历史上**已经误点过一次，那个浮层还挂在 DOM 上、并且会一直跟着
/// 聊天页 —— 用户看到的就是「从设置返回聊天页后，上层残留子智能体列表」。
///
/// 所以离开官方设置场景时无条件跑一遍清理，做三件事（全部幂等）：
///
/// 1. **关掉设置面板**：有 `button[class*="close"]` 就点它；没有就
///    `visibility:hidden`（`close()` 的清 `activeId` 语义在 Dart 侧已有，
///    这里只保证 DOM 上看不见）；
/// 2. **关掉官方其他浮层**：
///    - 先派发一次 Escape —— 官方 `closeTopModal(document)` 监听 Escape
///      （`settings-general/src/client/index.ts:226` 一带），能关掉正常的
///      Modal / Popover / Menu；
///    - Escape 关不掉的（比如某些 portal 直接挂 body）逐个 `remove()`：
///      选择器只认 **`document.body` 直接子节点**上的
///      `[role="dialog"]`（**排除** `[data-shortcut-modal]`）、`[role="menu"]`、
///      `[role="listbox"]`。
///      **绝不碰 `#root` 里的任何东西** —— 那是聊天页本体，删了整页会白。
/// 3. **移除我们注入的 focus 样式**（[kSettingsFocusCss] 的 `<style>`）。
///
/// 返回：清掉的浮层数（点关闭算 1、每个被 remove 的算 1），测试据此断言。
const String kSettingsCleanupJs = r'''
(function () {
  var removed = 0;

  // ① 设置面板本体：能点关闭就点，不能就藏起来。
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel !== null) {
    var closeBtn = panel.querySelector('button[class*="close"]');
    if (closeBtn !== null) {
      closeBtn.click();
      removed += 1;
    } else {
      var root = panel.parentElement || panel;
      panel.style.visibility = 'hidden';
      root.style.visibility = 'hidden';
      removed += 1;
    }
  }

  // ② 官方其他浮层：先 Escape（官方 closeTopModal 监听它）。
  try {
    var evt = new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true });
    document.dispatchEvent(evt);
    if (document.body) document.body.dispatchEvent(evt);
  } catch (e) { /* 老 WebView 不支持 KeyboardEvent 构造时忽略 */ }

  // ③ Escape 关不掉的残留：只删 body 的直接子浮层，绝不碰 #root。
  var leftover = document.body.querySelectorAll(':scope > [role="dialog"], :scope > [role="menu"], :scope > [role="listbox"]');
  for (var i = leftover.length - 1; i >= 0; i--) {
    var node = leftover[i];
    if (node === null) continue;
    if (node.hasAttribute('data-shortcut-modal')) continue;
    if (node.parentNode) {
      node.parentNode.removeChild(node);
      removed += 1;
    }
  }

  // ④ 我们注入的「藏顶部」样式（幂等：没有就跳过）。
  var style = document.getElementById(__DSHR_FOCUS_ID__);
  if (style !== null && style.parentNode) {
    style.parentNode.removeChild(style);
    removed += 1;
  }
  // ⑤ open() 注入的临时「露出侧栏」样式——必须清掉，否则侧栏的
  //    display:block !important 会永久盖过我们的隐藏 CSS。
  var openStyle = document.getElementById('__dshr_open_temp__');
  if (openStyle !== null && openStyle.parentNode) {
    openStyle.parentNode.removeChild(openStyle);
    removed += 1;
  }
  return removed;
})()
''';

/// 显示 / 隐藏面板（**不关闭**，状态保留）。
///
/// 只改 portal 根（面板的 `parentElement`，也就是 `SettingsRoot.tsx:71`
/// 那个 `.overlay`）的 `visibility` / `pointerEvents`；React 不接管这两个内联
/// 样式，所以重新渲染不会把它们抹掉。
///
/// `__DSHR_VISIBLE__` 是 `'visible'` / `'hidden'`。
const String kSettingsVisibilityJsTemplate = r'''
(function () {
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel === null) return 0;
  var root = panel.parentElement || panel;
  var value = __DSHR_VISIBLE__;
  var hidden = value === 'hidden';
  var nodes = [panel, root];
  for (var i = 0; i < nodes.length; i++) {
    nodes[i].style.visibility = hidden ? 'hidden' : '';
    nodes[i].style.pointerEvents = hidden ? 'none' : '';
  }
  return 1;
})()
''';

/// 关闭面板：点官方面板头部的关闭按钮。
///
/// 官方源码（`SettingsRoot.tsx:99-104`）：
/// ```tsx
/// <button type="button" className={css.close} onClick={onClose}>
/// ```
/// `onClose` = `actions.close`（`SettingsRoot.tsx:208` `onClose={close}`），
/// 也就是 `shell-store.ts:21` 的 `close` —— **只在真正退出设置流程时**用它；
/// 平时返回一级页走 [kSettingsVisibilityJsTemplate]。
const String kSettingsCloseJs = r'''
(function () {
  var panel = document.querySelector('[data-shortcut-modal="settings"]');
  if (panel === null) return 1;
  var btn = panel.querySelector('button[class*="close"]');
  if (btn === null) return 0;
  btn.click();
  return 1;
})()
''';

/// 「视觉欺骗」的样式表：藏掉面板顶部三席，给 `options` 让开原生页头。
///
/// 官方布局（`SettingsRoot.module.css` 的 `.panel`）：
/// ```css
/// grid-template-areas: 'title header' 'nav options';
/// ```
/// 手机宽度（`@media (max-width: 767px)`）改成
/// `'title header' 'nav nav' 'options options'`。把 `title / header / nav`
/// 三个席位 `display:none` 之后，前两行（`auto`）高度归零，`options` 独占
/// `minmax(0, 1fr)` → **自动全屏**，不用改 `grid-template-*`。
///
/// `padding-top` 是给 [kOfficialSettingsHeaderHeight] 那个原生页头让位
/// （官方 `.options` 原本是 `padding: 0 24px 24px`）。
///
/// **只在设置场景生效**：工具区打开别的面板时不能把它的 tab 也藏了。
const String kSettingsFocusCss = '''
[data-shortcut-modal="settings"] [class*="navTitle"],
[data-shortcut-modal="settings"] > [class*="header"],
[data-shortcut-modal="settings"] > [class*="nav"] {
  display: none !important;
}
[data-shortcut-modal="settings"] > [class*="options"] {
  padding-top: 56px !important;
}
''';

/// 读分区清单时用的临时样式：把面板整体藏起来（避免「取一次清单闪一下面板」）。
///
/// `:has()` 在安卓 WebView（Chromium 105+）可用，`shell_injection.dart` 已经在
/// 用同一写法（`div:has(> [class*="sidebarCol"])`）。
const String kSettingsProbeCss = '''
body > div[role="presentation"]:has([data-shortcut-modal="settings"]) {
  visibility: hidden !important;
}
[data-shortcut-modal="settings"] {
  visibility: hidden !important;
}
''';

// ───────────────────────────────────────────────────────────────────────────
// 模型
// ───────────────────────────────────────────────────────────────────────────

/// 官方面板里的一个分区（官方五个固定分区之一，或某个第三方插件注册的）。
@immutable
class OfficialSectionEntry {
  const OfficialSectionEntry({required this.id, required this.label, required this.order});

  /// 稳定 id。官方分区用官方 id（`general` / `models` / …）；
  /// 第三方分区官方不给 id（只能从 DOM 读 label），这里用
  /// `third-party:<label>` 兜一个。
  final String id;

  /// 官方当前语言下的导航文案（DOM 里 `.navLabel` 的文本）。点它用这个。
  final String label;

  /// 顺序（= DOM 里 navCell 的先后，官方已按 `order` 排序过；
  /// 见 `dsh-client-ui-settings-general/src/client/index.ts:162-176`）。
  final int order;

  @override
  bool operator ==(Object other) =>
      other is OfficialSectionEntry && other.id == id && other.label == label && other.order == order;

  @override
  int get hashCode => Object.hash(id, label, order);

  @override
  String toString() => 'OfficialSectionEntry($id, $label, $order)';
}

/// 打开官方分区失败的具体原因（F5：每种原因对应一句不同的提示）。
enum OfficialSettingsOpenFailure {
  /// 页面里找不到侧栏的设置触发按钮（官方 web 还没渲染出来）。
  noTriggerButton,

  /// 点了触发按钮，但面板始终没挂到 DOM 上。
  panelNotMounted,

  /// 面板开着，但里面没有我们想点的那个分区（主机没装 / 没启用该插件）。
  sectionNotFound,
}

/// [OfficialSettingsBridge.enter] 的结果：成功 / 失败 + 失败原因。
@immutable
class OfficialSettingsEnterResult {
  const OfficialSettingsEnterResult.success()
    : ok = true,
      failure = null;

  const OfficialSettingsEnterResult.failed(this.failure) : ok = false;

  final bool ok;

  /// 失败原因（`ok == true` 时为 `null`）。
  final OfficialSettingsOpenFailure? failure;

  @override
  String toString() => ok ? 'OfficialSettingsEnterResult(success)' : 'OfficialSettingsEnterResult(${failure?.name})';
}

/// 原生页头该回到哪一层。
enum OfficialSettingsReturnTo {
  /// 回一级页（设置首页）。
  first,

  /// 回第三方插件二级页。
  thirdParty,
}

/// 当前正停在哪个官方分区上（`null` = 不在官方设置场景）。
@immutable
class OfficialSettingsScene {
  const OfficialSettingsScene({
    required this.sectionId,
    required this.sectionLabel,
    this.returnTo = OfficialSettingsReturnTo.first,
  });

  /// 分区 id（官方 id 或 `third-party:<label>`），只用于状态与测试断言。
  final String sectionId;

  /// 分区在 DOM 里的 label —— 点 navCell 用它。
  final String sectionLabel;

  final OfficialSettingsReturnTo returnTo;

  @override
  String toString() => 'OfficialSettingsScene($sectionId, $sectionLabel, ${returnTo.name})';
}

// ───────────────────────────────────────────────────────────────────────────
// JS channel 中继
// ───────────────────────────────────────────────────────────────────────────

/// JS → Dart 的分区清单中继（`dshrSettingsChannel` 的唯一落点）。
///
/// [DshChatWebView] 注册 channel 后把每条 `postMessage` 原样丢进来；
/// [OfficialSettingsBridge.fetchSections] 在这里等。
class SettingsChannelHub {
  final StreamController<String> _messages = StreamController<String>.broadcast();

  /// 收到的原始消息（JSON 字符串）。
  Stream<String> get messages => _messages.stream;

  /// 是否已关闭（测试里判断 dispose）。
  bool get isClosed => _messages.isClosed;

  void add(String message) {
    if (_messages.isClosed) return;
    _messages.add(message);
  }

  void dispose() => _messages.close();
}

/// 全局唯一的分区清单中继（换主机时随 [officialSettingsBridgeProvider] 一起重建）。
final settingsChannelHubProvider = Provider<SettingsChannelHub>((ref) {
  final hub = SettingsChannelHub();
  ref.onDispose(hub.dispose);
  return hub;
});

// ───────────────────────────────────────────────────────────────────────────
// 就绪状态 / 场景状态
// ───────────────────────────────────────────────────────────────────────────

/// 当前官方设置场景；`null` = 不在场景里。
///
/// 换主机 / 重连时自动清空：面板是旧 WebView 里的 DOM，连接一变就作废了。
final officialSettingsSceneProvider =
    NotifierProvider<OfficialSettingsSceneNotifier, OfficialSettingsScene?>(
      OfficialSettingsSceneNotifier.new,
      name: 'officialSettingsScene',
    );

class OfficialSettingsSceneNotifier extends Notifier<OfficialSettingsScene?> {
  @override
  OfficialSettingsScene? build() {
    // 连接状态一变（换主机 / 重连 / 断开）就地清空场景。
    ref.watch(connectionStateProvider);
    return null;
  }

  /// 进入某个官方分区。
  void enter({
    required String sectionId,
    required String sectionLabel,
    OfficialSettingsReturnTo returnTo = OfficialSettingsReturnTo.first,
  }) {
    state = OfficialSettingsScene(
      sectionId: sectionId,
      sectionLabel: sectionLabel,
      returnTo: returnTo,
    );
  }

  /// 离开场景（`hide()` 由壳层负责，本 notifier 只改状态）。
  void leave() {
    if (state != null) state = null;
  }
}

/// 「请壳层打开某个官方分区」的请求（一级页 / 第三方插件页写它）。
///
/// 为什么走 provider 而不是直接调壳层方法：设置页是 `Navigator.push` 出来的
/// 独立路由，拿不到 `ShellScaffold` 的 State；而导航状态机必须只有一处
/// （`app_shell.dart` 的 PopScope 旁边）。所以用「单向请求 → 壳层执行」。
@immutable
class OfficialSettingsOpenRequest {
  const OfficialSettingsOpenRequest({
    required this.sectionId,
    required this.sectionLabel,
    this.returnTo = OfficialSettingsReturnTo.first,
  });

  /// 分区 id（官方 id 或 `third-party:<label>`）。
  final String sectionId;

  /// 分区在官方 DOM 里的 label（点 navCell 用它）。
  final String sectionLabel;

  /// 返回时回哪一层。
  final OfficialSettingsReturnTo returnTo;

  @override
  bool operator ==(Object other) =>
      other is OfficialSettingsOpenRequest &&
      other.sectionId == sectionId &&
      other.sectionLabel == sectionLabel &&
      other.returnTo == returnTo;

  @override
  int get hashCode => Object.hash(sectionId, sectionLabel, returnTo);

  @override
  String toString() => 'OfficialSettingsOpenRequest($sectionId, $sectionLabel, ${returnTo.name})';
}

/// 「请壳层打开官方分区」的请求槽；`null` = 没有待处理请求。
///
/// 壳层处理完会把它清回 `null`（这样下一次同一个分区也能再触发一次 listen）。
final officialSettingsOpenRequestProvider =
    NotifierProvider<OfficialSettingsOpenRequestNotifier, OfficialSettingsOpenRequest?>(
      OfficialSettingsOpenRequestNotifier.new,
      name: 'officialSettingsOpenRequest',
    );

class OfficialSettingsOpenRequestNotifier extends Notifier<OfficialSettingsOpenRequest?> {
  @override
  OfficialSettingsOpenRequest? build() => null;

  void request(OfficialSettingsOpenRequest request) => state = request;

  void clear() => state = null;
}

/// 原生页头「‹ 返回」的退出请求计数器。
///
/// 页头在 `ChatPage` 的 Stack 里（见 `chat_page.dart`），状态机在壳层
/// （`app_shell.dart`）；两者之间用一个只增计数器单向通知，避免把导航逻辑塞进
/// 页头 widget。
final officialSettingsExitRequestProvider =
    NotifierProvider<OfficialSettingsExitRequestNotifier, int>(
      OfficialSettingsExitRequestNotifier.new,
      name: 'officialSettingsExitRequest',
    );

class OfficialSettingsExitRequestNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void requestExit() => state = state + 1;
}

// ───────────────────────────────────────────────────────────────────────────
// 桥
// ───────────────────────────────────────────────────────────────────────────

/// 官方面板的读写桥。
///
/// 只做 DOM 操作，不做导航 —— 导航状态机在 `app_shell.dart`。
class OfficialSettingsBridge {
  OfficialSettingsBridge({
    required this.controller,
    required this.hub,
    this.pollInterval = kOfficialSectionsPollInterval,
    this.pollAttempts = kOfficialSectionsPollAttempts,
  });

  final WebViewController controller;

  /// JS channel 中继（`fetchSections` 在这里等 `postMessage`）。
  final SettingsChannelHub hub;

  /// 读 navCell 的重试间隔 / 次数（测试注入 0 间隔跳着等）。
  final Duration pollInterval;
  final int pollAttempts;

  /// 官方面板当前是否**挂在 DOM 里**（是否被打开过）。
  bool panelMounted = false;

  /// 官方面板当前是否**可见**（`visibility` 没被设成 hidden）。
  bool panelVisible = false;

  /// 当前场景写入了 [kSettingsFocusCss] 吗。
  bool focusCssApplied = false;

  /// 上一次 [open] 是否点到了触发按钮（用来区分「没按钮」与「面板没起来」）。
  bool _lastOpenClicked = false;

  // ── 基础 ────────────────────────────────────────────────────────────────

  Future<Object?> _eval(String js) async {
    try {
      final Object raw = await controller.runJavaScriptReturningResult(js);
      // D1：每次 JS 的**原始返回值**都打出来（三态码 / JSON 都在这里）。
      diag('bridge.eval', 'eval raw', raw);
      return raw;
    } on Object catch (error) {
      // D1：只打异常类型与消息，不打整条 JS（可能含 label 之外的东西）。
      diagError('bridge.eval', 'eval failed', error);
      return null;
    }
  }

  Future<void> _run(String js) async {
    try {
      await controller.runJavaScript(js);
      diag('bridge.run', 'run ok');
    } on Object catch (error) {
      // 页面还没就绪 / 已换页：调用方有轮询/兜底，这里不抛。
      diagError('bridge.run', 'run failed', error);
    }
  }

  /// 把 `runJavaScriptReturningResult` 的返回值归一成纯文本。
  ///
  /// 真机日志实锤（0.1.17）：安卓 WebView 的 `evaluateJavascript` 返回 JS 字符串时会
  /// 包成 **JSON 字符串**（首尾带 `"`），例如 raw=`"clicked label=账号菜单"`。
  /// `open()` 用 `startsWith('clicked')` 判断时被引号卡住，误判成 noTriggerButton，
  /// 三步时序第一步就中断（elapsed 仅 44ms）。这里统一剥掉首尾引号与空白。
  static String plainString(Object? value) {
    if (value == null) return '';
    String s = value.toString().trim();
    // JSON 字符串可能带转义引号，先去外层一对引号，再去残留转义。
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      s = s.substring(1, s.length - 1);
    }
    return s.replaceAll(r'\"', '"').trim();
  }

  /// `runJavaScriptReturningResult` 的真假归一（安卓 `evaluateJavascript` 的
  /// 返回形态不一：bool / num / 带引号的字符串）。
  static bool truthy(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final String trimmed = value.trim().replaceAll('"', '');
      return trimmed == 'true' || trimmed == '1';
    }
    return false;
  }

  /// 幂等写 / 清一条 `<style id>`（与 `shell_injection.dart` 同一写法）。
  Future<void> _setStyle(String id, String css) async {
    await _run(_buildStyleJs(id: id, css: css));
  }

  static String _buildStyleJs({required String id, required String css}) => '''
(function () {
  var id = ${jsonEncode(id)};
  var css = ${jsonEncode(css)};
  var el = document.getElementById(id);
  if (css === '') {
    if (el !== null) el.parentNode.removeChild(el);
    return 'ok';
  }
  if (el === null) {
    el = document.createElement('style');
    el.id = id;
    (document.head || document.documentElement).appendChild(el);
  }
  if (el.textContent !== css) el.textContent = css;
  return 'ok';
})()
''';

  /// 轮询直到 [probe] 返回真值；超时返回 `false`。
  Future<bool> _pollUntil(Future<bool> Function() probe) async {
    for (var attempt = 0; attempt < pollAttempts; attempt++) {
      if (await probe()) return true;
      if (attempt < pollAttempts - 1) await Future<void>.delayed(pollInterval);
    }
    return false;
  }

  // ── 面板开关 ─────────────────────────────────────────────────────────────

  /// 打开面板（已开则空操作），并等它真的挂到 DOM 上。
  Future<bool> open() async {
    // 第一/二步合并：先确保侧栏抽屉是打开的（官方窄屏下 sidebarCol 带 inert，
    // inert 子树内 click 不派发到 React —— 0.1.20 真机 adb 取证的总根因），
    // 再点账号菜单 trigger。抽屉打开是异步动画，所以对两者一起轮询。
    bool opened = false;
    String lastInfo = '';
    for (int attempt = 0; attempt < pollAttempts; attempt++) {
      final String step1 = plainString(await _eval(kSettingsOpenStep1DrawerJs));
      if (attempt == 0) diag('bridge.open', 'drawer', step1);
      if (step1.startsWith('already-open')) {
        opened = true;
        break;
      }
      if (step1.startsWith('no-leading-seat') ||
          step1.startsWith('no-drawer-toggle')) {
        diag('bridge.open', 'drawer failed', step1);
        _lastOpenClicked = false;
        return false;
      }
      // 抽屉已开（或刚点开）：下一轮点账号菜单。
      final String step2 = plainString(await _eval(kSettingsOpenMenuJs));
      lastInfo = step2;
      if (step2.startsWith('clicked') || step2.startsWith('already-open')) {
        diag('bridge.open', 'menu trigger', 'attempt=$attempt $step2');
        opened = true;
        break;
      }
      if (attempt == pollAttempts - 1) {
        diag('bridge.open', 'menu trigger', 'give up $step2');
      }
      await Future<void>.delayed(pollInterval);
    }
    if (!opened) {
      _lastOpenClicked = false;
      diag('bridge.open', 'open failed', lastInfo);
      return false;
    }
    _lastOpenClicked = true;

    // 第三步：轮询点菜单里的「设置」项（菜单 portal 到 body，React 异步渲染）。
    bool clickedSetting = false;
    for (int attempt = 0; attempt < pollAttempts; attempt++) {
      final Object? raw = await _eval(kSettingsClickMenuItemJs);
      final String info = plainString(raw);
      if (info.startsWith('clicked-setting') || info.startsWith('panel-already')) {
        diag('bridge.open', 'menu item', 'attempt=$attempt $info');
        clickedSetting = true;
        break;
      }
      if (attempt == pollAttempts - 1) {
        diag('bridge.open', 'menu item', 'give up $info');
      }
      await Future<void>.delayed(pollInterval);
    }
    if (!clickedSetting) return false;

    // 第四步：等面板真正挂到 DOM。
    final mounted = await _pollUntil(() async => truthy(await _eval(kSettingsPanelProbeJs)));
    diag('bridge.open', 'mounted', mounted);
    if (mounted) {
      panelMounted = true;
      panelVisible = true;
    }
    return mounted;
  }

  /// 显示 / 隐藏面板（不改官方 store 状态）。
  Future<void> setVisible(bool visible) async {
    diag('bridge.visible', 'setVisible', visible);
    await _run(
      kSettingsVisibilityJsTemplate.replaceFirst(
        '__DSHR_VISIBLE__',
        jsonEncode(visible ? 'visible' : 'hidden'),
      ),
    );
    if (panelMounted) panelVisible = visible;
    diag('bridge.visible', 'setVisible done', 'visible=$panelVisible mounted=$panelMounted');
  }

  /// 写 / 清「藏顶部」样式。
  Future<void> applyFocusCss(bool on) async {
    if (on) {
      await _setStyle(kSettingsFocusStyleId, kSettingsFocusCss);
    } else {
      await _setStyle(kSettingsFocusStyleId, '');
    }
    focusCssApplied = on;
    diag('bridge.focusCss', 'applied', on);
  }

  /// 按 label 点分区（面板必须已打开）；带重试，覆盖「刚 open 还没渲染完」。
  ///
  /// F5：返回三态码而不是 bool —— 见 [kSettingsSelectJsTemplate]。
  /// 重试期间一旦拿到 [kSettingsSelectClicked] 就立刻成功；只有在**最后一次**
  /// 尝试仍是 `2`（面板在、label 不在）时才把「分区不存在」这个结论带出去，
  /// 因为刚挂载的面板可能还没渲染完 navCell。
  Future<int> selectLabelCode(String label) async {
    final js = kSettingsSelectJsTemplate.replaceFirst('__DSHR_LABEL__', jsonEncode(label));
    int last = kSettingsSelectNotMounted;
    // D1：label 与重试次数上限先打，后面每条 attempt 再带 `attempt=n code=x`。
    diag('bridge.select', 'label', '$label attempts=$pollAttempts');
    for (var attempt = 0; attempt < pollAttempts; attempt++) {
      final Object? raw = await _eval(js);
      final int code = _selectCode(raw);
      diag('bridge.select', 'attempt', 'attempt=$attempt code=$code raw=$raw');
      if (code == kSettingsSelectClicked) {
        diag('bridge.select', 'clicked', 'label=$label attempt=$attempt');
        return kSettingsSelectClicked;
      }
      last = code;
      if (attempt < pollAttempts - 1) await Future<void>.delayed(pollInterval);
    }
    diag('bridge.select', 'give up', 'label=$label last=$last');
    return last;
  }

  /// 把 JS 返回值归一成三个返回码之一。
  static int _selectCode(Object? value) {
    if (value is bool) return value ? kSettingsSelectClicked : kSettingsSelectNotMounted;
    if (value is num) return value.toInt();
    if (value is String) {
      final String trimmed = value.trim().replaceAll('"', '');
      final int? parsed = int.tryParse(trimmed);
      if (parsed != null) return parsed;
      return truthy(trimmed) ? kSettingsSelectClicked : kSettingsSelectNotMounted;
    }
    return kSettingsSelectNotMounted;
  }

  /// 按 label 点分区，只关心成没成（保留旧接口，供既有调用方/测试使用）。
  Future<bool> selectLabel(String label) async =>
      await selectLabelCode(label) == kSettingsSelectClicked;

  /// 进入某个分区：写「藏顶部」→（必要时）打开 → 点分区 →（[reveal] 时）显示。
  ///
  /// [reveal] 为 false 时**全程保持隐藏**：壳层用它先把面板备好再把设置路由弹掉，
  /// 用户看不到「设置页滑出 → 聊天页 → 面板弹出」的三段闪烁。
  ///
  /// 失败时把原因分出来（F5），上层按原因给不同的文案。
  Future<OfficialSettingsEnterResult> enter({required String label, bool reveal = true}) async {
    // 0.1.11（方案 C）：耗时是「WebView 是否被节流」的唯一客观指标 ——
    // 真机 `fps 1.28 / 单帧 2.8s` 时这条能到 3s+；宿主页把设置路由摘掉后应显著变短。
    final Stopwatch watch = Stopwatch()..start();
    diag('bridge.enter', 'start', 'label=$label reveal=$reveal panelMounted=$panelMounted');
    // 0.1.20：先摘掉「隐藏官方侧边栏」样式并暂停自动注入，否则侧栏抽屉永远是
    // 关闭态、`sidebarCol` 带 inert，账号菜单（在侧栏里）的 click 不派发到 React。
    // 宿主页的不透明加载层盖着屏幕，用户看不到侧栏/抽屉的真实出现。
    await suspendHideSidebar();
    await applyFocusCss(true);
    final bool opened;
    if (panelMounted) {
      opened = true;
    } else {
      opened = await open();
    }
    if (!opened) {
      await applyFocusCss(false);
      // 失败也要恢复侧栏隐藏，否则用户会看到官方侧栏。
      await restoreHideSidebar();
      // 点不到触发按钮（官方 web 没渲染完）与「点了但面板没起来」分开报。
      final OfficialSettingsOpenFailure failure = _lastOpenClicked
          ? OfficialSettingsOpenFailure.panelNotMounted
          : OfficialSettingsOpenFailure.noTriggerButton;
      // D1：失败原因单独一条，真机上一眼看出是哪一类。
      diag('bridge.enter', 'failure', 'label=$label reason=${failure.name} elapsed=${watch.elapsedMilliseconds}ms');
      return OfficialSettingsEnterResult.failed(failure);
    }
    if (!reveal) await setVisible(false);
    final int code = await selectLabelCode(label);
    if (code != kSettingsSelectClicked) {
      await applyFocusCss(false);
      await restoreHideSidebar();
      final OfficialSettingsOpenFailure failure = code == kSettingsSelectLabelMissing
          ? OfficialSettingsOpenFailure.sectionNotFound
          : OfficialSettingsOpenFailure.panelNotMounted;
      diag('bridge.enter', 'failure', 'label=$label code=$code reason=${failure.name} elapsed=${watch.elapsedMilliseconds}ms');
      return OfficialSettingsEnterResult.failed(failure);
    }
    if (reveal) await setVisible(true);
    diag('bridge.enter', 'success', 'label=$label code=$code elapsed=${watch.elapsedMilliseconds}ms');
    return const OfficialSettingsEnterResult.success();
  }

  /// 返回一级页：**隐藏而非关闭**（`close()` 会清 `activeId`，见库注释）。
  Future<void> hide() async {
    diag('bridge.hide', 'hide start');
    await applyFocusCss(false);
    await setVisible(false);
    // 离开场景：恢复侧栏隐藏（否则用户会看到官方侧栏）。
    await restoreHideSidebar();
    diag('bridge.hide', 'hide done', 'visible=$panelVisible mounted=$panelMounted');
  }

  /// 摘掉「隐藏官方侧边栏」样式并暂停自动注入（进设置场景用）。
  Future<void> suspendHideSidebar() async {
    dshrHideSidebarSuspended = true;
    try {
      final String r = plainString(await _eval(kRemoveHideSidebarJs));
      diag('bridge.sidebar', 'hide css removed', r);
      // 抽屉是异步动画：给 React 两帧时间让 inert 解除。
      await Future<void>.delayed(const Duration(milliseconds: 60));
    } on Object catch (error) {
      diagError('bridge.sidebar', 'remove hide css failed', error);
    }
  }

  /// 恢复「隐藏官方侧边栏」样式（离开设置场景用）。
  Future<void> restoreHideSidebar() async {
    dshrHideSidebarSuspended = false;
    try {
      await _eval(buildHideSidebarJs());
      diag('bridge.sidebar', 'hide css restored');
    } on Object catch (error) {
      diagError('bridge.sidebar', 'restore hide css failed', error);
    }
  }

  /// 真正退出设置流程：恢复可见 → 点官方关闭按钮。
  Future<void> close() async {
    diag('bridge.close', 'close start', 'mounted=$panelMounted');
    await applyFocusCss(false);
    await restoreHideSidebar();
    if (!panelMounted) {
      // 面板根本没开过：只保证样式干净。
      diag('bridge.close', 'skip (not mounted)');
      return;
    }
    await setVisible(true);
    await _eval(kSettingsCloseJs);
    panelMounted = false;
    panelVisible = false;
    diag('bridge.close', 'close done');
  }

  /// 清掉 WebView 里的官方浮层残留（F5 补充兜底，见 [kSettingsCleanupJs]）。
  ///
  /// 幂等：没有浮层时返回 0，不抛。Dart 侧状态（`panelMounted` 等）由调用方
  /// 自行决定怎么改（清理通常发生在「已经决定离开场景」之后）。
  Future<int> cleanupOverlays() async {
    final js = kSettingsCleanupJs.replaceFirst(
      '__DSHR_FOCUS_ID__',
      jsonEncode(kSettingsFocusStyleId),
    );
    final Object? raw = await _eval(js);
    final int count;
    if (raw is num) {
      count = raw.toInt();
    } else if (raw is String) {
      count = int.tryParse(raw.trim().replaceAll('"', '')) ?? 0;
    } else {
      count = 0;
    }
    // D1：清掉几个浮层（0 = 本来就没有残留，幂等）。
    diag('bridge.cleanup', 'removed', 'count=$count raw=$raw');
    if (count > 0) {
      // 清理过就说明面板大概率已经不在了，本地标记一并归零。
      panelMounted = false;
      panelVisible = false;
      focusCssApplied = false;
    }
    return count;
  }

  /// 切主机 / 页面被重建：本地状态作废（不碰已消失的 DOM）。
  void resetLocalState() {
    diag('bridge.reset', 'resetLocalState', 'mounted=$panelMounted visible=$panelVisible');
    panelMounted = false;
    panelVisible = false;
    focusCssApplied = false;
  }

  // ── 读分区清单 ───────────────────────────────────────────────────────────

  /// 读面板里的分区清单，并**只返回第三方分区**（官方五个固定分区被排除）。
  ///
  /// 流程（规格 C）：临时隐藏 → 打开面板 → 轮询等 `navCell`
  /// （[pollInterval] × [pollAttempts]）→ 读 label → `postMessage` 回 Dart
  /// → 关面板。本该由「刚打开面板」产生的副作用全部回滚，用户看不到闪烁。
  Future<List<OfficialSectionEntry>> fetchSections() async {
    List<OfficialSectionEntry>? reported;
    final StreamSubscription<String> sub = hub.messages.listen((String message) {
      final parsed = parseSectionsMessage(message);
      if (parsed == null) return;
      reported ??= filterThirdPartySections(parsed);
    });
    final bool alreadyMounted = panelMounted;
    diag('bridge.fetchSections', 'start', 'alreadyMounted=$alreadyMounted');
    try {
      // 面板本来没开：先挂临时隐藏样式，避免取清单时闪一下。
      if (!alreadyMounted) await _setStyle(kSettingsProbeStyleId, kSettingsProbeCss);
      if (!alreadyMounted) {
        if (!await open()) throw const OfficialSettingsException(kOfficialSettingsOpenFailedMessage);
      }
      for (var attempt = 0; attempt < pollAttempts && reported == null; attempt++) {
        await _run(kSettingsReportSectionsJs);
        if (reported != null) break;
        if (attempt < pollAttempts - 1) await Future<void>.delayed(pollInterval);
      }
      if (reported == null) {
        diag('bridge.fetchSections', 'timeout');
        throw const OfficialSettingsException('未能读取官方设置分区清单，请稍后重试');
      }
      diag('bridge.fetchSections', 'third-party sections', reported!.length);
      return reported!;
    } finally {
      await sub.cancel();
      if (!alreadyMounted) {
        await _setStyle(kSettingsProbeStyleId, '');
        await close();
      }
    }
  }

  /// 解析 channel 上报的 `{labels:[...], active:...}`。
  ///
  /// 返回 `null` = 不是本 channel 的合法载荷（忽略，不抛）。
  static List<OfficialSectionEntry>? parseSectionsMessage(String message) {
    final String trimmed = message.trim();
    if (trimmed.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final Object? labels = decoded['labels'];
    if (labels is! List) return null;
    final result = <OfficialSectionEntry>[];
    var order = 0;
    for (final Object? raw in labels) {
      if (raw is! String) continue;
      final String label = raw.trim();
      if (label.isEmpty) continue;
      result.add(OfficialSectionEntry(id: 'panel:$label', label: label, order: order));
      order += 1;
    }
    return result.isEmpty ? null : result;
  }

  /// 从整份清单里挑出第三方分区（按 DOM 顺序 = 官方 order）。
  static List<OfficialSectionEntry> filterThirdPartySections(List<OfficialSectionEntry> all) {
    final result = <OfficialSectionEntry>[];
    for (final entry in all) {
      if (kOfficialSettingsLabels.contains(entry.label)) continue;
      result.add(
        OfficialSectionEntry(
          id: 'third-party:${entry.label}',
          label: entry.label,
          order: result.length,
        ),
      );
    }
    return result;
  }
}

/// 桥接层自己抛的错误（页面没就绪 / 读不到清单）。
class OfficialSettingsException implements Exception {
  const OfficialSettingsException(this.message);

  final String message;

  @override
  String toString() => message;
}

// ───────────────────────────────────────────────────────────────────────────
// 原生页头（视觉欺骗的第二半：官方面板藏了顶部，这里补一条原生页头）
// ───────────────────────────────────────────────────────────────────────────

/// 盖在 WebView 顶部 56dp 的原生页头：「‹ 返回 + 居中标题」。
///
/// 高度、字号、返回热区全部对齐 `settings_home.dart` 的 44 高顶栏那套设计语言
/// （17/600 标题、18 号返回图标、44×44 热区），只是整体高 56
/// （[kOfficialSettingsHeaderHeight]），因为官方内容需要更宽松的让位。
class OfficialSettingsHeader extends StatelessWidget {
  const OfficialSettingsHeader({super.key, required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final DswTokens t = context.dsw;
    return Material(
      color: t.bgPrimary,
      child: SizedBox(
        height: kOfficialSettingsHeaderHeight,
        child: Row(
          children: <Widget>[
            Semantics(
              button: true,
              label: '返回',
              child: InkWell(
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                onTap: onBack,
                child: SizedBox(
                  width: 44,
                  height: kOfficialSettingsHeaderHeight,
                  child: Center(
                    child: DswIcon(
                      DswIcons.chevronLeft,
                      size: 18,
                      color: t.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: kOfficialSettingsTitleSize,
                  fontWeight: DswTokens.weightSemiBold,
                  color: t.textPrimary,
                ),
              ),
            ),
            // 与左返回等宽的占位，保证标题真的居中。
            const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }
}
