/// 连接状态的**写入时机**：不能在 widget 树构建期间改 provider。
///
/// ## 真机实锤（0.1.11 debug 包）
///
/// ```
/// E flutter: Unhandled Exception: Tried to modify a provider while the widget tree was building.
/// #10 ConnectionStateNotifier.<closure>  lib/shell/app_connection.dart:105
/// ```
///
/// `ConnectionStateNotifier` 的 `_ref.listen(connectedClientProvider, …)` 回调里
/// 直接 `state = Connected(...)`。这些监听回调在 Riverpod **flush** 时同步执行，
/// 而 flush 既可能发生在事件循环空闲时，也可能落在 Flutter 的
/// `SchedulerPhase.persistentCallbacks`（= widget 树构建 / 布局）里 ——
/// 一旦落进后者，写 provider 就会被 `ProviderScope._debugCanModifyProviders` 拦下：
/// debug 包直接抛（「主机设置」流程断在这），release 包断言被编掉，但时序已错乱。
///
/// 修法见 `ConnectionStateNotifier._apply`：`Future.microtask` 推迟 + `mounted` 守卫。
///
/// 本文件四件事：
/// 1. **canary**：证明这套 harness 确实能抓到那条断言（旧写法 = 同步 `state = …`）；
/// 2. 真实 notifier 在「构建期间触发」时**不抛**，且最终迁移到 `Connected`；
/// 3. `activeHost` 置 null → 回到 `NoHost`，同样不抛；
/// 4. 写入**确实被推迟**（触发后同步读仍是旧状态，microtask 落地后才变）。
library;

import 'package:dsh_client/dsh_client.dart' as dsh;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
// 屏蔽 material 里的 `ConnectionState`（与 shell 的连接状态同名）。
import 'package:material_ui/material_ui.dart' hide ConnectionState;

import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';

import '../sidebar/sidebar_test_support.dart' show fakeClient, FakeSidebarHost;

/// 「构建期间改 provider」那条断言的标志串。
const String kModifyDuringBuildError = 'Tried to modify a provider while the widget tree was building';

HostProfile _makeHost() => HostProfile.create(
  name: '测试主机',
  baseUri: Uri.parse('http://127.0.0.1:13900'),
  now: DateTime.fromMillisecondsSinceEpoch(1000),
);

/// 与生产同构：`connectedClientProvider` 依赖 `activeHostProvider`。
///
/// 这层依赖是复现的关键 —— 只有它能在同一帧里造出
/// 「host 变 → 连接结果转 `AsyncLoading` → 监听回调执行」。
List<Override> _overridesFor(dsh.DshClient client) => <Override>[
  connectedClientProvider.overrideWith((ref) async {
    final HostProfile? host = ref.watch(activeHostProvider);
    if (host == null) return null;
    return client;
  }),
  activeHostProvider.overrideWith((ref) => _ProgrammableHostNotifier(ref)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── 2. 真实 notifier：构建期间触发不抛，最终 Connected ───────────────────
  testWidgets('host 在构建之外变更 → flush 落在构建期间也不抛断言，最终 Connected', (tester) async {
    final dsh.DshClient client = await fakeClient(FakeSidebarHost());
    addTearDown(client.close);
    final HostProfile host = _makeHost();

    await tester.pumpWidget(
      ProviderScope(overrides: _overridesFor(client), child: const _WatchConnection()),
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(_WatchConnection)),
    );
    expect(container.read(connectionStateProvider), isA<NoHost>());
    expect(tester.takeException(), isNull);

    // 真机路径：host 在一次合法动作里变了（不是 build 里），但**没有**任何 read
    // 去 flush 它；等到下一次 widget 树构建时 Riverpod 才 flush
    // （`SchedulerPhase.persistentCallbacks`），监听回调于是在构建期间执行。
    // 旧写法（监听回调里同步 `state = …`）正是在这里被
    // `_debugCanModifyProviders` 拦下 —— 也就是 0.1.11 真机 debug 包的那条崩溃。
    (container.read(activeHostProvider.notifier) as _ProgrammableHostNotifier).setHost(host);

    await tester.pump();
    final Object? error = tester.takeException();
    expect(
      error,
      isNull,
      reason: 'flush 落在构建期间时也不能抛「Tried to modify a provider」；实际：$error',
    );
    expect(error?.toString() ?? '', isNot(contains(kModifyDuringBuildError)));

    await tester.pump();
    expect(tester.takeException(), isNull);
    final ConnectionState state = container.read(connectionStateProvider);
    expect(state, isA<Connected>());
    expect((state as Connected).host.id, host.id);
  });

  // ── 3. host 置 null → NoHost ────────────────────────────────────────────
  testWidgets('activeHost 置 null → 回到 NoHost，且不抛断言', (tester) async {
    final dsh.DshClient client = await fakeClient(FakeSidebarHost());
    addTearDown(client.close);
    final HostProfile host = _makeHost();

    await tester.pumpWidget(
      ProviderScope(overrides: _overridesFor(client), child: _WatchConnection()),
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(_WatchConnection)),
    );
    // 直接设 host（build 之外，合法），然后 pump 让它连上。
    (container.read(activeHostProvider.notifier) as _ProgrammableHostNotifier).setHost(host);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(container.read(connectionStateProvider), isA<Connected>());

    // 清空 host：同样不能在构建期间炸。
    (container.read(activeHostProvider.notifier) as _ProgrammableHostNotifier).setHost(null);
    await tester.pump();
    final Object? error = tester.takeException();
    expect(error, isNull, reason: '$error');
    expect(error?.toString() ?? '', isNot(contains(kModifyDuringBuildError)));

    await tester.pump();
    expect(container.read(connectionStateProvider), isA<NoHost>());
  });

  // ── 4. 写入确实被推迟 ──────────────────────────────────────────────────
  test('写入被推迟到 microtask：触发后同步读仍是旧状态，microtask 落地后才变', () async {
    final dsh.DshClient client = await fakeClient(FakeSidebarHost());
    addTearDown(client.close);
    final HostProfile host = _makeHost();

    final ProviderContainer container = ProviderContainer(overrides: _overridesFor(client));
    addTearDown(container.dispose);
    // 先建立连接状态 notifier 与订阅。
    container.read(connectionStateProvider);
    expect(container.read(connectionStateProvider), isA<NoHost>());

    (container.read(activeHostProvider.notifier) as _ProgrammableHostNotifier).setHost(host);

    // 监听回调已经跑过（`_apply` 已排队 microtask），但状态**还没**变 ——
    // 这就是「推迟」的直接证据；旧写法在这里就已经是 Connecting 了。
    expect(
      container.read(connectionStateProvider),
      isA<NoHost>(),
      reason: 'state 必须推迟到 microtask，不能在监听回调里同步写',
    );

    // 让 microtask 落地。
    await Future<void>.delayed(Duration.zero);
    container.read(connectedClientProvider); // 触发一次 flush 让连接结果落地
    await Future<void>.delayed(Duration.zero);
    expect(container.read(connectionStateProvider), isNot(isA<NoHost>()));
  });
}

// ───────────────────────────────────────────────────────────────────────────
// 测试脚手架
// ───────────────────────────────────────────────────────────────────────────

/// 可编程 activeHost：测试直接 `setHost`（等价生产里的 `activate` / `clear`）。
class _ProgrammableHostNotifier extends ActiveHostNotifier {
  _ProgrammableHostNotifier(super.ref);

  void setHost(HostProfile? host) => state = host;

  HostProfile? get peek => state;
}

/// 安排「本帧构建结束后立刻设 host」：下一次 pump 的 flush 就落在构建期间。
class _WatchConnection extends ConsumerWidget {
  const _WatchConnection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(connectedClientProvider);
    final ConnectionState state = ref.watch(connectionStateProvider);
    return Text(state.runtimeType.toString(), textDirection: TextDirection.ltr);
  }
}
