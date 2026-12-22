/// 「当前 WebView 里有没有开着官方面板」的 DOM 探针 + 关闭脚本（B5）。
///
/// ## 官方锚点（只读源码核对过）
///
/// * `dsh-client-ui-layout/src/client/AppFrame.tsx:46-49`
///   ```tsx
///   function MainPanel({ usePanelInfo, renderSlot }) {
///     const panelId = usePanelInfo(info => info.activePanelId)
///     return <div className={css.mainPanel} data-global-panel={panelId !== null || undefined}>
///       {renderSlot('main', {}, { entryKey: panelId ?? 'conversation' })}
///     </div>
///   }
///   ```
///   → `activePanelId !== null` 时中栏容器上会有 `data-global-panel` 属性；
///   聊天（会话）态没有这个属性。**这是全仓唯一稳定的「面板是否打开」标记**。
/// * 关闭面板没有按钮：官方 `ctx.layout.selectPanel(null)` 只暴露给插件上下文
///   （`layout/src/client/service.ts:72-78` + `index.ts:191` 的 `reflect.provide`），
///   不挂 `window`。但 `ui-workspace/src/client/navigation.ts:294` 的
///   `openSession()` 内部就是 `replaceMain(target, …, 'reveal')`，
///   而 `replaceMain` 末尾（同文件 `:552`）会 `selectPanel(null)`。
///   所以**点一下任意会话行**（`Rows.tsx:657` 的 `[data-row-key^="session:"]`）
///   等价于关闭面板、回到聊天。
///
/// ## 兜底
///
/// 官方若某天改了 `data-global-panel`，壳层自己记的 `_currentPanelId`（打开面板
/// 成功时写入）继续生效 —— 见 `app_shell.dart` 的 `_panelOpen`。
library;

/// 当前是否有官方面板打开：返回 1 = 面板态，0 = 聊天态。
///
/// 同时兼容两种写法：属性存在（值可能是空串）与 `data-global-panel="true"`。
const String kPanelOpenProbeJs = r'''
(function () {
  return document.querySelector('[data-global-panel]') === null ? 0 : 1;
})()
''';

/// 关闭面板：先点当前会话行，没有当前行就点第一行。
///
/// 返回 1 = 点到了（面板会由官方自己切回聊天），0 = 页面里一行会话都没有
/// （例如工作区还没加载完）—— 调用方据此决定是否提示。
const String kClosePanelJs = r'''
(function () {
  var row = document.querySelector('[data-row-key^="session:"][aria-selected="true"]');
  if (row === null) row = document.querySelector('[data-row-key^="session:"]');
  if (row === null) return 0;
  row.click();
  return 1;
})()
''';
