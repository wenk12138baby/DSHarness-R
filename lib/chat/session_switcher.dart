/// 会话切换：把 WebView 里的官方 dsh web 切到指定的会话。
///
/// ## 调研结论（决定实现方式的事实）
///
/// 1. **官方 web 没有 URL 路由。** 在整个前端 bundle
///    `dsh-web-frontend/dist/assets/index-Ciz7DZxv.js` 里 grep
///    `location.hash` / `location.search` / `URLSearchParams` /
///    `pushState` / `window.name` 全部为 0 命中；`ui-layout` 的
///    `service.ts` / `stores.ts` 也只维护 store 状态。→
///    **「URL 参数切会话」不可行**（这条要在集成时告诉主智能体）。
///
/// 2. **没有可用的 JS 全局入口。** `AppWebEntry`（`packages/client/web/lib/index.js`
///    `lib/types/boot.js`）把 cordis `Context` 保存在实例字段 `this.ctx` 上，
///    从不写到 `window`。bundle 里唯一暴露的全局是 `__DSH_BOOT__` /
///    `__DSH_BOOT_READY__` / `__DSH_TRANSPORT__` / `__ModuleLoader__` /
///    `dshDesktopBoot`（`web/lib/index.js` 中 `applyIndexInjections` 的
///    `globalThis[row.name] = row.value`），全都拿不到 `ctx.sessions` 或
///    `ctx.uiWorkspace`。→ **不能直接调 `uiWorkspace.openSession()`**。
///
/// 3. **但会话行是可点中的 DOM。** `dsh-client-ui-workspace/src/client/rows/Rows.tsx:657`
///    给每个会话行写了 `data-row-key={"session:" + node.id}`，同处
///    `onClick={() => { onOpen(node.id) }}`，`onOpen` 来自
///    `WorkspaceBrowser.tsx:961 guardedOpen → open`，最终是
///    `index.ts:341 open: openSession` → `uiWorkspace.openSession()` →
///    `navigation.ts replaceMain()`。这正是官方侧边栏点击的行为。
///    `display:none` 不会阻止 `.click()` 派发到 React 的根监听器，
///    所以隐藏侧边栏后仍可用它切会话。
///
/// 4. **兜底用持久化选择 + 重载。** `ui-workspace/src/client/navigation.ts`
///    的 `selection` store 用 `persist: { name: 'dsh.sessions.current' }`，
///    落 localStorage；`watchNavigation()` 冷启动时 `restoreSelection()`
///    读它并 `replaceMain()`。所以「写 localStorage → reload」等价于
///    「URL 兜底」的位置。见 [kFallbackPersistJs]。
library;

import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'shell_injection.dart' show buildHideSidebarJs;

// ─────────────────────────────────────────────────────────────────────────────
// JS 片段：全部集中在此，每条注明出处。
// ─────────────────────────────────────────────────────────────────────────────

/// 读「官方 web 当前正在显示哪个会话」。
///
/// 返回 `data-row-key` 的完整值，如 `"session:abc"`；没有选中行时返回空串。
/// 出处：`Rows.tsx:657` `data-row-key={"session:" + node.id}`、
/// `Rows.tsx:664` `aria-selected={selected}`（`selected = node.id === currentId`）。
///
/// `onPageReady` 的重放就靠它判「已是当前会话 → 不必再切」，这是断掉
/// 「reload → onPageReady → 再 switchTo → 再 reload」死循环的关键一步。
const String kCurrentSessionJs = r'''
(function () {
  var row = document.querySelector('[data-row-key^="session:"][aria-selected="true"]');
  return row === null ? '' : (row.getAttribute('data-row-key') || '');
})()
''';

/// 目标会话行是否已经出现在官方侧的 DOM 里。
///
/// 返回 1 = 行已渲染，0 = 还没有。
///
/// 新建会话走的是宿主 API（`session/create`），官方 web 收到 `$events` 的
/// `api-session/added` 之后才会加行；所以「点了新建但行还没出现」是**正常**
/// 的中间态，必须等待而不是 reload（dsh-Go 的 `startNewSession` 也是点完
/// `sleep(500)` 等 composer 换掉，从不 reload）。
const String kRowExistsJsTemplate = r'''
(function () {
  var id = __DSH_R_SESSION_ID__;
  return document.querySelector('[data-row-key="session:' + id + '"]') === null ? 0 : 1;
})()
''';

/// 探测官方 web 是否已就绪、且会话行渲染完毕。
///
/// 返回 1 = 可用，0 = 未就绪。
/// - `[data-row-key^="session:"]` —— `ui-workspace/.../rows/Rows.tsx:657`
///   会话行的 `data-row-key`。
/// - `[role="treeitem"]` —— 同文件 `role="treeitem"`（分组行亦可）。
/// - `[class*="mainPanel"]` / `[class*="centerCol"]` —— AppFrame 的中栏容器
///   （`AppFrame.tsx:291-293` 的 `css.centerCol`、`AppFrame.tsx:58`
///   `css.mainPanel`）。用「包含子串」而不是写死 `pI_x6G_` 前缀，DSH 升级换
///   哈希也不会误判。
const String kProbeJs = r'''
(function () {
  var frame = document.querySelector('[class*="mainPanel"], [class*="centerCol"]');
  if (frame === null) return 0;
  var rows = document.querySelectorAll('[data-row-key^="session:"]');
  return rows.length > 0 ? 1 : 0;
})()
''';

/// 点击指定会话行。
///
/// 返回码（用数字而非字符串，避免安卓 `evaluateJavascript` 把字符串包成
/// `"..."` 造成判等麻烦）：
///   2 = 该会话已是当前会话（`aria-selected="true"`，无需再点）
///   1 = 找到并点击了
///   0 = 行不在 DOM 里（未展开的工作区分组 / 超过了每组的 5 行水位线，
///       见 `WorkspaceBrowser.tsx:55 SESSION_WATERMARK_BASE = 5`）
///
/// 出处：`Rows.tsx:657` `data-row-key`；`Rows.tsx:664` `aria-selected={selected}`；
/// `Rows.tsx:668` `onClick={() => { onOpen(node.id) }}`。
const String kClickSessionJsTemplate = r'''
(function () {
  var id = __DSH_R_SESSION_ID__;
  var sel = '[data-row-key="session:' + id + '"]';
  var row = document.querySelector(sel);
  if (row === null) return 0;
  if (row.getAttribute('aria-selected') === 'true') return 2;
  row.click();
  return 1;
})()
''';

/// 点击后确认当前会话确实切过去了。
///
/// 返回 1 = 已是当前会话，0 = 还没切。
/// 出处：`Rows.tsx:664` `aria-selected={selected}`，`selected = node.id === currentId`，
/// `currentId` 由 `mainView` 引用计数算出（`WorkspaceBrowser.tsx:327-329`）。
const String kVerifySessionJsTemplate = r'''
(function () {
  var id = __DSH_R_SESSION_ID__;
  var row = document.querySelector('[data-row-key="session:' + id + '"]');
  if (row === null) return 0;
  return row.getAttribute('aria-selected') === 'true' ? 1 : 0;
})()
''';

/// 兜底：把目标会话写进官方「当前会话」持久化槽位。
///
/// 出处：`ui-workspace/src/client/navigation.ts`
/// `this.selection = createSnapshotStore<MainSelection>({}, { persist: { name: 'dsh.sessions.current' } })`；
/// 键名常量与 `createSnapshotStore` 的 `EN(e, t)` 实现见
/// `packages/client/store/lib/index.js`（`localStorage.setItem(t, JSON.stringify(state))`，
/// 本机 `index-Ciz7DZxv.js` 中函数 `EN` 同款实现）。
/// 冷启动读取方：`navigation.ts restoreSelection()`。
const String kFallbackPersistJsTemplate = r'''
(function () {
  var id = __DSH_R_SESSION_ID__;
  try {
    localStorage.setItem('dsh.sessions.current', JSON.stringify({ sessionId: id }));
    return 1;
  } catch (e) {
    return 0;
  }
})()
''';

/// 重载后轮询：页面 `complete` 且会话行已渲染才继续。
const String kReloadReadyJs = r'''
(function () {
  if (document.readyState !== 'complete') return 0;
  var rows = document.querySelectorAll('[data-row-key^="session:"]');
  return rows.length > 0 ? 1 : 0;
})()
''';

/// 清掉兜底写入的槽位（切会话失败时不要把官方状态改脏）。
const String kClearFallbackJs = r'''
(function () {
  try {
    localStorage.removeItem('dsh.sessions.current');
    return 1;
  } catch (e) {
    return 0;
  }
})()
''';

/// 点官方 web 侧栏里的「新会话」按钮（B1 修复的核心）。
///
/// ## 为什么是「点官方按钮」而不是「API 建会话 + 切过去」
///
/// 旧链路是 `session/create`（Host API）→ 写 `activeSessionProvider` →
/// `switchTo(新 id)` 去官方侧栏找那一行 → 找不到（官方要走 `$events` 的
/// `api-session/added` 才渲染行）→ 轮询 5s 超时 → reload → 仍无行 →
/// 「无法切换到该会话」。根因是**新会话的 DOM 行在官方侧尚未存在**。
///
/// dsh-Go 的官方做法（照抄依据）：
/// * `app/lib/ui/web/web_target.dart:52-53`：`newSession` 是 `DshWebTarget` 的一个
///   独立目标（「Starts a new conversation (the sidebar's 新会话); ignores sessionId」）；
/// * `app/assets/web/dsh_web_open.js:281-291` `startNewSession(r)`：**只点按钮**——
///   `side.querySelector('button[class*="_newSession"]')`，退路是
///   `byName(side, 'button', ['新会话','新对话','New session','New chat'])`，
///   然后 `await sleep(500)` 等官方把 composer 换掉；**全程不 reload、不调 API**；
/// * `app/assets/web/dsh_web_state.js:5-50`：切换结果由官方的持久化槽位
///   `localStorage['dsh.sessions.current'].sessionId` 变化回报给 App。
///
/// 所以这里同样只做一次 DOM 点击，然后轮询「官方当前会话变了」，把新 id 报回去；
/// 官方自己创建、自己切换、自己渲染行。
///
/// 返回码：1 = 点到了按钮，0 = 没找到按钮。
///
/// 出处：`SidebarRoot.tsx:389-398`（`button.newSession`，`aria-label={t('session.new.label')}`，
/// zh 文案「新会话」）；`HeaderLeadingControls.tsx:51-61` 是同名按钮的桌面变体。
const String kStartNewSessionJs = r'''
(function () {
  var side = document.querySelector('[data-slot="sidebar"]');
  var button = null;
  if (side) {
    button = side.querySelector('button[class*="newSession"]');
    if (button === null) {
      var named = side.querySelectorAll('button');
      for (var i = 0; i < named.length; i++) {
        var label = named[i].getAttribute('aria-label') || '';
        if (label === '新会话' || label === '新对话' ||
            label === 'New session' || label === 'New chat') { button = named[i]; break; }
      }
    }
  }
  if (button === null) {
    var all = document.querySelectorAll('button[aria-label]');
    for (var j = 0; j < all.length; j++) {
      var name = all[j].getAttribute('aria-label') || '';
      if (name === '新会话' || name === '新对话' ||
          name === 'New session' || name === 'New chat') { button = all[j]; break; }
    }
  }
  if (button === null) return 0;
  button.click();
  return 1;
})()
''';

/// 读官方「当前会话」：先看 DOM 的 `aria-selected` 行，再看持久化槽位。
///
/// 返回 `"session:<id>"` 或空串。DOM 优先是因为它才是「用户此刻看到的那一屏」；
/// `localStorage['dsh.sessions.current']`（`navigation.ts` 的 persist 槽）是
/// dsh-Go `dsh_web_state.js` 用的回报通道，作为刚点完、React 还没重绘时的兜底。
const String kNewSessionProbeJs = r'''
(function () {
  var row = document.querySelector('[data-row-key^="session:"][aria-selected="true"]');
  if (row !== null) return row.getAttribute('data-row-key') || '';
  try {
    var stored = JSON.parse(localStorage.getItem('dsh.sessions.current') || '{}') || {};
    return stored.sessionId ? ('session:' + stored.sessionId) : '';
  } catch (e) {
    return '';
  }
})()
''';

/// 会话切换器。
///
/// 策略（对应任务书的「JS 注入为主，只修循环」）：
/// 1. **已是当前会话就不动**：先读 `[aria-selected="true"]` 的 `data-row-key`
///    （[kCurrentSessionJs]）比对，相同直接返回成功 —— 这一步让
///    `onPageReady` 的重放变成空操作，是 0.1.3 修「新建会话一直刷新」的核心；
/// 2. JS 注入：点官方侧边栏里那条会话行，等它变成 `aria-selected`；
/// 3. **行还没渲染就等，不 reload**：新建会话走宿主 API，官方 web 要等
///    `$events` 的 `api-session/added` 才加行；按 [pollInterval] 轮询
///    「行存在了吗」（最多 [rowWaitTimeout]），出现后再点；
/// 4. 等超时 / 点不动 → 写 `localStorage['dsh.sessions.current']` 后重载，
///    由官方 `restoreSelection()` 打开；**同一目标只 reload 一次**
///    （[_reloadedFor]），第二次直接失败，避免无界循环；
/// 5. URL 兜底不可行（官方 web 无任何 URL 路由），报告中已注明。
///
/// 另有一条 dsh-Go 的「用户一碰即停」（`dsh_web_open.js:122-130` 的
/// `takeOver`）：轮询/点击期间若用户触摸了 WebView，[cancelAutoSwitch] 会置
/// [_userTookOver]，下一次检查即放弃，绝不在用户手下继续点。
class SessionSwitcher {
  SessionSwitcher(
    this._controller, {
    this.cssInjector,
    this.clickSettleTimeout = const Duration(milliseconds: 900),
    this.reloadTimeout = const Duration(seconds: 25),
    this.pollInterval = const Duration(milliseconds: 250),
    this.rowWaitTimeout = const Duration(seconds: 5),
    this.newSessionTimeout = const Duration(seconds: 1),
  });

  final WebViewController _controller;

  /// 重载后重新注入「隐藏侧边栏」CSS 的回调。
  ///
  /// `DshChatWebView` 的 `onPageFinished` 本身也会注入，这里是在切换器内部
  /// 重载时主动补一次，保证不依赖上层接线。
  final Future<void> Function()? cssInjector;

  /// 点击后等待 `aria-selected` 生效的时间。
  final Duration clickSettleTimeout;

  /// 兜底重载后等待页面就绪的时间。
  final Duration reloadTimeout;

  /// 轮询间隔。
  final Duration pollInterval;

  /// 等待「目标会话行出现在官方 DOM 里」的上限。
  ///
  /// 新建会话在官方侧要先走 `$events` 才渲染出行，5s 是实测冷启动的宽松值
  /// （dsh-Go 给新会话 composer 的等待是 500ms，但它不涉及列表行）。
  final Duration rowWaitTimeout;

  /// 点「新会话」后等官方把当前会话换掉的时长。
  ///
  /// dsh-Go `dsh_web_open.js:290` 是 `sleep(500)`（它不关心返回的 id），
  /// 这里要多读一次 `aria-selected`，留 1s 余量。
  final Duration newSessionTimeout;

  /// 已经为哪个 sessionId 做过一次兜底重载。
  ///
  /// 对应 dsh-Go `dsh_web_open.js:356` 的 `hopped` 标记：**同一目标只允许
  /// reload 一次**。没有它，「点不到行 → reload → 页面就绪 → 再点不到 →
  /// 再 reload」就是一条无界循环，表现正是「聊天页一直刷新」。
  String? _reloadedFor;

  /// 已做过一次兜底重载的目标 id（`null` = 还没 reload 过）。
  ///
  /// 只读暴露给测试与诊断用。
  String? get reloadedFor => _reloadedFor;

  /// 用户是否已经接管（自动切换已停手）。
  bool get userTookOver => _userTookOver;

  /// 用户已经在 WebView 上摸过了，自动切换立即停手。
  ///
  /// 对应 dsh-Go `dsh_web_open.js:122-130` `takeOver` 的 `stopped`。一旦置位，
  /// 之后的轮询/点击全部放弃（用户自己点了会话，不该被脚本抢回来）。
  bool _userTookOver = false;

  /// 用户触摸了 WebView：放弃正在进行的自动切换。
  ///
  /// 由 `ChatPage` 通过 `Listener`（`onPointerDown`）接到 WebView 外层调用。
  /// 幂等，可随时重复调用。
  void cancelAutoSwitch() => _userTookOver = true;

  /// 用户开始新一轮操作（例如又点了一次侧边栏）：允许自动切换重新工作。
  void resumeAutoSwitch() => _userTookOver = false;

  /// **一次性**的重放判定：WebView 当前显示的会话是否就是 [sessionId]。
  ///
  /// 供 `ChatPage.onPageReady` 使用 —— 只有「不是」才需要动，于是
  /// 「reload 完再重放」自然终止（reload 之后当前会话就是目标，返回 true）。
  Future<bool> showsSession(String sessionId) async {
    final id = sessionId.trim();
    if (id.isEmpty) return false;
    try {
      final value = await _controller.runJavaScriptReturningResult(kCurrentSessionJs);
      final raw = value is String ? value.trim().replaceAll('"', '') : '$value';
      return raw == 'session:$id';
    } on Object {
      return false;
    }
  }

  /// 目标会话行是否已经出现在官方 DOM 里。
  Future<bool> _rowExists(String sessionId) async {
    final js = kRowExistsJsTemplate.replaceFirst(
      '__DSH_R_SESSION_ID__',
      jsonEncode(sessionId),
    );
    try {
      return _asInt(await _controller.runJavaScriptReturningResult(js)) == 1;
    } on Object {
      return false;
    }
  }

  /// 探测官方 web 是否暴露了可用的切会话入口。
  Future<bool> probe() async {
    try {
      final value = await _controller.runJavaScriptReturningResult(kProbeJs);
      return _asInt(value) == 1;
    } on Object {
      return false;
    }
  }

  /// 切到指定会话；返回是否成功。
  ///
  /// [sessionId] 是官方会话 id（字符串，来自 host 的 session 列表）。
  ///
  /// 已经是当前会话时直接成功且**不产生任何点击 / 重载**（幂等）。
  Future<bool> switchTo(String sessionId) async {
    final id = sessionId.trim();
    if (id.isEmpty) return false;
    resumeAutoSwitch();

    // ── 0. 已经是当前会话：什么都不用做 ──────────────────────────────
    if (await showsSession(id)) return true;

    // ── 1. JS 注入为主（行不在 DOM 时先等它出现）──────────────────────
    if (await _clickViaJs(id)) return true;

    // 用户已经接管：不要 reload 去覆盖他正在看的页面。
    if (_userTookOver) return false;

    // ── 2. 兜底：持久化选择 + 重载（同一目标只一次）────────────────────
    if (_reloadedFor == id) return false;
    _reloadedFor = id;
    return _reloadWithPersistedSelection(id);
  }

  /// 尝试点击会话行并等它被选中。任一步失败返回 false（不抛异常）。
  ///
  /// 行不在 DOM 时**先轮询等待**（新会话靠 `$events` 才出行），超时才交给兜底。
  Future<bool> _clickViaJs(String sessionId) async {
    final clickJs = kClickSessionJsTemplate.replaceFirst(
      '__DSH_R_SESSION_ID__',
      jsonEncode(sessionId),
    );

    // 行还没渲染（新建会话的常态）：按 pollInterval 等，最多 rowWaitTimeout。
    final rowDeadline = DateTime.now().add(rowWaitTimeout);
    while (!await _rowExists(sessionId)) {
      if (_userTookOver) return false;
      if (!DateTime.now().isBefore(rowDeadline)) {
        // 等不到：这次不点了，交给 switchTo 的兜底（可能 reload 一次）。
        return false;
      }
      await Future<void>.delayed(pollInterval);
    }
    if (_userTookOver) return false;

    int code;
    try {
      code = _asInt(await _controller.runJavaScriptReturningResult(clickJs));
    } on Object {
      return false;
    }
    // 0 = 行不在 DOM（刚还在、这一瞬又被重渲染掉）：交给兜底。
    if (code == 0) return false;
    // 2 = 已经是当前会话，视为成功。
    if (code == 2) return true;

    // 点击已派发，等 React 把它渲染成选中态。
    final verifyJs = kVerifySessionJsTemplate.replaceFirst(
      '__DSH_R_SESSION_ID__',
      jsonEncode(sessionId),
    );
    final deadline = DateTime.now().add(clickSettleTimeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollInterval);
      if (_userTookOver) return false;
      try {
        if (_asInt(await _controller.runJavaScriptReturningResult(verifyJs)) == 1) {
          return true;
        }
      } on Object {
        // 页面可能在切换中重绘，继续等。
      }
    }
    return false;
  }

  /// 兜底：写官方持久化槽位 → 重载 → 等就绪 → 重新注入 CSS。
  Future<bool> _reloadWithPersistedSelection(String sessionId) async {
    final persistJs = kFallbackPersistJsTemplate.replaceFirst(
      '__DSH_R_SESSION_ID__',
      jsonEncode(sessionId),
    );
    try {
      final written = _asInt(await _controller.runJavaScriptReturningResult(persistJs));
      if (written != 1) return false;
    } on Object {
      return false;
    }

    try {
      await _controller.reload();
    } on Object {
      return false;
    }

    // 轮询到页面 complete 且会话行已渲染。
    final deadline = DateTime.now().add(reloadTimeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollInterval);
      try {
        if (_asInt(await _controller.runJavaScriptReturningResult(kReloadReadyJs)) == 1) {
          break;
        }
      } on Object {
        // 页面还没起来（reload 过程中 runJavaScript 会失败）：继续等。
      }
    }
    if (DateTime.now().isAfter(deadline)) {
      // 超时：把槽位清掉，避免官方下次冷启动打开一个不确定的会话。
      await _quietly(kClearFallbackJs);
      return false;
    }

    await cssInjector?.call();

    // 重载后官方 restoreSelection 是异步的（要先拿 workspace/session 列表），
    // 再给它一点时间把会话切过去；切不过去就认失败。
    final restoreDeadline = DateTime.now().add(clickSettleTimeout);
    final verifyJs = kVerifySessionJsTemplate.replaceFirst(
      '__DSH_R_SESSION_ID__',
      jsonEncode(sessionId),
    );
    while (DateTime.now().isBefore(restoreDeadline)) {
      try {
        if (_asInt(await _controller.runJavaScriptReturningResult(verifyJs)) == 1) {
          return true;
        }
      } on Object {
        // 同上。
      }
      await Future<void>.delayed(pollInterval);
    }
    return false;
  }

  Future<void> _quietly(String js) async {
    try {
      await _controller.runJavaScriptReturningResult(js);
    } on Object {
      // 清理失败不影响结果。
    }
  }

  /// 读官方当前会话 id（`aria-selected` 行优先，持久化槽位兜底）。
  ///
  /// 返回的 id **不带** `session:` 前缀；没有会话时返回 `null`。
  Future<String?> currentSessionId() async {
    try {
      final value = await _controller.runJavaScriptReturningResult(kNewSessionProbeJs);
      final raw = value is String ? value.trim().replaceAll('"', '') : '$value';
      if (!raw.startsWith('session:')) return null;
      final id = raw.substring('session:'.length).trim();
      return id.isEmpty ? null : id;
    } on Object {
      return null;
    }
  }

  /// **新建会话（B1 修复）**：点官方侧栏的「新会话」按钮，等官方自己切过去，
  /// 返回新会话 id；点不到按钮 / 等不到切换则返回 `null`。
  ///
  /// 与旧 `switchTo(新 id)` 的关键差别：
  /// * 旧路径先调 Host API 建会话（官方 DOM 里还没有行）再去找那一行 → 必然超时；
  /// * 本方法完全交给官方：官方点击 = 官方创建 + 官方切换 + 官方渲染行，
  ///   我们只在旁边守着 `aria-selected` / 持久化槽位的变化（dsh-Go 同款）。
  ///
  /// [before] 是点击**之前**的当前会话 id（可为 null）。等待 [newSessionTimeout]
  /// （dsh-Go 给 500ms，这里放宽到 [rowWaitTimeout] 的 1/5，即 1s，覆盖冷启动
  /// 后首次点击的重绘延迟）。
  Future<String?> startNewSession({String? before}) async {
    resumeAutoSwitch();
    final String? previous = before ?? await currentSessionId();

    int code;
    try {
      code = _asInt(await _controller.runJavaScriptReturningResult(kStartNewSessionJs));
    } on Object {
      return null;
    }
    if (code != 1) return null;

    final deadline = DateTime.now().add(newSessionTimeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(pollInterval);
      if (_userTookOver) return null;
      final String? id = await currentSessionId();
      if (id != null && id != previous) return id;
    }
    return null;
  }

  /// 重载后的 CSS 注入用（供上层直接调用，方便测试替换）。
  Future<void> injectSidebarCss() async {
    try {
      await _controller.runJavaScript(buildHideSidebarJs());
    } on Object {
      // 页面未就绪：忽略。
    }
  }
}

/// 把 `runJavaScriptReturningResult` 的返回值归一成 int。
///
/// 安卓走 `evaluateJavascript`（`android_webview_controller.dart:522-534`），
/// 会在返回 `'true'/'false'` 时给出 bool、数字时给出 num，其余是原始字符串；
/// iOS 亦可能返回字符串。这里都兜住。
int _asInt(Object? value) {
  if (value is bool) return value ? 1 : 0;
  if (value is num) return value.toInt();
  if (value is String) {
    final trimmed = value.trim().replaceAll('"', '');
    if (trimmed == 'true') return 1;
    if (trimmed == 'false') return 0;
    return int.tryParse(trimmed) ?? -1;
  }
  return -1;
}
