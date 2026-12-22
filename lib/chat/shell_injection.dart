/// 注入官方 web 的 DOM 调整：只隐藏官方侧栏列（含左上角那个侧栏图标座位）。
///
/// ## F1（0.1.5 真机反馈）：整个「接管左上角图标」的 idea 回退
///
/// U7 曾把 `[data-shell-leading]` 留着、再用捕获阶段监听把官方
/// `[data-sidebar-opener]` 的点击改成一条 JS channel 消息去开原生抽屉。
/// 真机结果是**左上角出现两个侧栏图标（原生 + 官方），而且都点不动** ——
/// 官方那个按钮在我们的 `display:none` 侧栏列之外，点它只会切换官方抽屉状态，
/// 而官方抽屉又被 CSS 藏了，视觉上就是「没反应」。
///
/// 用户决策：放弃这个 idea，**退回 0.1.4 的行为 —— 什么都不显示**。
/// 于是：
/// * CSS 恢复 `[data-shell-leading] { display: none !important; }`；
/// * 删除点击改写脚本、自建兜底按钮、`dshrOpenDrawer` JS channel、
///   `lib/shell/drawer_request.dart` 与壳层的 `ref.listen(drawerOpenRequestProvider)`。
///
/// ## 官方锚点（只读源码核对过）
///
/// * 座位容器：`dsh-client-ui-layout/src/client/AppFrame.tsx:332`
///   `<div className={css.leadingSeat} data-shell-leading>`
/// * 座位内的按钮：`dsh-client-ui-sidebar/src/client/HeaderLeadingControls.tsx:36`
///   `<button data-sidebar-opener … aria-label={t('toggle.open')}>`
library;

import 'dart:convert';

/// 隐藏官方侧栏列 / 抽屉遮罩 / 左上角侧栏图标座位，并压平 grid 轨道的样式表。
///
/// `[data-shell-leading]` 从 U7 起被恢复显示过一版，0.1.5 又按真机反馈藏回去
/// （F1：不显示任何官方侧栏入口，抽屉只靠左缘手势打开）。
const String kHideSidebarCss = '''
[class*="sidebarCol"] {
  display: none !important;
}
[class*="drawerMask"] {
  display: none !important;
}
[data-shell-leading] {
  display: none !important;
}
div:has(> [class*="sidebarCol"]) {
  grid-template-columns: 0px minmax(0px, 1fr) 0px !important;
}
''';

/// JS 模板；`__DSH_R_CSS__` 是样式表的 JSON 字面量。
///
/// 只做一件事：幂等写入 `<style>`。没有任何事件监听、没有 DOM 按钮。
const String kShellInjectionJsTemplate = r'''
(function () {
  var id = '__dshr_hide_sidebar__';
  var css = __DSH_R_CSS__;
  var el = document.getElementById(id);
  if (el === null) {
    el = document.createElement('style');
    el.id = id;
    (document.head || document.documentElement).appendChild(el);
  }
  if (el.textContent !== css) el.textContent = css;
  return 'ok';
})()
''';

/// 生成可执行的注入脚本（幂等：`<style id>` 已存在且内容一致则只补一次）。
String buildHideSidebarJs() => kShellInjectionJsTemplate.replaceFirst(
  '__DSH_R_CSS__',
  jsonEncode(kHideSidebarCss),
);

/// 移除「隐藏官方侧边栏」样式，恢复官方布局。
///
/// **为什么需要**（0.1.20 真机 adb 取证结论）：官方唯一的设置入口在侧栏里
/// （`SettingsRoot.triggerRow` → 账号菜单，`SidebarRoot.footArea/settingsArea`），
/// 而窄屏下官方给 `sidebarCol` 加 **`inert`** 属性——inert 子树内所有用户交互
/// 事件都不分发，程序化 `.click()` 也无效（`dispatchEvent` 返回 true 但 React
/// 的 onClick 不执行）。我们长期把 `[data-shell-leading]`（里面藏着官方的
/// 「打开侧边栏」抽屉开关）也 `display:none` 了，导致抽屉永远关着、inert 永不
/// 解除，设置入口彻底不可达。
///
/// 进入官方设置场景时调用本函数摘掉样式，再走官方真实路径：
/// 点「打开侧边栏」→ inert 解除 → 点账号菜单 → 点「设置」。
const String kRemoveHideSidebarJs = r'''
(function () {
  var el = document.getElementById('__dshr_hide_sidebar__');
  if (el !== null && el.parentNode) {
    el.parentNode.removeChild(el);
    return 'removed';
  }
  return 'absent';
})()
''';

/// 设置场景激活期间跳过自动注入的全局开关。
///
/// `DshChatWebView.onPageFinished` / `onUrlChange` 会重复注入隐藏样式；
/// 进场景时若不清这个开关，SPA 的任何一次导航都会立刻把样式加回来，
/// 于是刚解除的 inert 又被关回去（0.1.19 及之前反复失败的原因之一）。
bool dshrHideSidebarSuspended = false;

/// 0.2.3：从官方侧栏 DOM 抓会话标题，回报给原生侧栏。
///
/// 为什么必须走 DOM：官方标题由 LLM 在首条消息后生成，客户端本地
/// `projections.apply('title')` 更新 UI（session.ts:402），Host **不重推**
/// `api-session/added`（index.ts:225 只在 created 时推），我们的原生侧栏
/// 因此永远拿不到标题，只能显示 sessionId 前缀。
/// 官方会话行 DOM：`[data-row-key="session:<id>"]` 内的
/// `[class*="title"]`（Rows.tsx:657 / :715）。
/// 消息前缀 [kSessionTitlesMessagePrefix] 让 Hub 的分区清单消费者忽略它。
const String kSessionTitlesMessagePrefix = 'DSHR_TITLES:';



/// 安装标题抓取定时器（幂等，每 2 秒抓一次；页面卸载自动失效）。
/// 标题由 LLM 异步生成，onPageFinished 时还没出现，必须轮询。
const String kInstallTitleWatcherJs = r'''
(function () {
  if (window.__dshrTitleWatcher) return 'already';
  window.__dshrTitleWatcher = setInterval(function () {
    var rows = document.querySelectorAll('[data-row-key^="session:"]');
    if (!rows.length) return;
    var out = {};
    for (var i = 0; i < rows.length; i++) {
      var key = rows[i].getAttribute('data-row-key') || '';
      var id = key.substring('session:'.length);
      var titleEl = id ? rows[i].querySelector('[class*="title"]') : null;
      var text = titleEl ? (titleEl.textContent || '').trim() : '';
      if (text && text !== '新会话' && text !== 'New session') out[id] = text;
    }
    if (window.dshrSettingsChannel && window.dshrSettingsChannel.postMessage) {
      window.dshrSettingsChannel.postMessage('DSHR_TITLES:' + JSON.stringify(out));
    }
  }, 2000);
  return 'installed';
})()
''';
