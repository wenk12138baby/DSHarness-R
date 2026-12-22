/// 集成层：把 host 层的「当前主机」与 api 层的 `dshClientProvider` 接起来。
///
/// 这是唯一同时 import `lib/host/` 与 `lib/api/` 的地方（两个子智能体各自不引用对方）。
///
/// 连接生命周期：
///   activeHostProvider 变化
///     → connectedClientProvider 重新求值
///         → 关闭上一个 DshClient（ref.onDispose）
///         → ConnectionFactory.connect(host)
///             → dshClientProvider 派生（覆盖 api 层的 UnimplementedError 默认）
///
/// 无主机 / 连接中 / 连接失败 由 [ConnectionState] 表达，`AppShell` 据此分叉。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart' as dsh;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateNotifier, StateNotifierProvider;

import '../api/api_providers.dart' as api;
import '../host/connection_factory.dart';
import '../host/host_providers.dart';
import '../host/host_profile.dart';
import 'diag.dart';

/// 连接状态（给 UI 用）。
sealed class ConnectionState {
  const ConnectionState();
}

/// 还没有配置任何主机。
final class NoHost extends ConnectionState {
  const NoHost();
}

/// 有主机，正在连接。
final class Connecting extends ConnectionState {
  const Connecting(this.host);
  final HostProfile host;
}

/// 已连接。
final class Connected extends ConnectionState {
  const Connected(this.host, this.client);
  final HostProfile host;
  final dsh.DshClient client;
}

/// 连接失败（网络 / 令牌无效 / 服务不在）。
final class ConnectionFailed extends ConnectionState {
  const ConnectionFailed(this.host, this.error, this.stackTrace);
  final HostProfile host;
  final Object error;
  final StackTrace stackTrace;
}

/// 连接工厂：随 host 仓库就绪。
final connectionFactoryProvider = FutureProvider<ConnectionFactory>((ref) async {
  final hosts = await ref.watch(hostRepositoryProvider.future);
  return ConnectionFactory(hosts: hosts);
});

/// 已连接的客户端；`null` 表示当前没有可用连接（无主机或失败）。
///
/// `dshClientProvider`（api 层）从这里派生，所以 api 层的所有 provider 在未连接时
/// 会抛 [StateError]——UI 必须先看 [connectionStateProvider] 再读 api 层。
final connectedClientProvider = FutureProvider<dsh.DshClient?>((ref) async {
  final host = ref.watch(activeHostProvider);
  if (host == null) return null;
  final factory = await ref.watch(connectionFactoryProvider.future);
  final client = await factory.connect(host);
  ref.onDispose(client.close);
  return client;
});

/// 把 api 层的 `dshClientProvider` 接到真实连接上（在 `ProviderScope.overrides` 里用）。
final dshClientOverride = api.dshClientProvider.overrideWith((ref) {
  final client = ref.watch(connectedClientProvider).value;
  if (client == null) {
    throw StateError('DSH 尚未连接：请先检查 connectionStateProvider');
  }
  return client;
});

/// 当前连接状态（供 AppShell 分叉与顶栏状态指示）。
final connectionStateProvider = StateNotifierProvider<ConnectionStateNotifier, ConnectionState>(
  ConnectionStateNotifier.new,
);

class ConnectionStateNotifier extends StateNotifier<ConnectionState> {
  ConnectionStateNotifier(this._ref) : super(const NoHost()) {
    // 跟随 activeHost 变化：有主机 → Connecting，无 → NoHost
    _sub1 = _ref.listen(activeHostProvider, (_, next) {
      // 值在这里就地捕获（见 [_apply] 的注释）。
      _apply(next == null ? const NoHost() : Connecting(next));
    });
    // 跟随连接结果：成功 → Connected，失败 → ConnectionFailed
    _sub2 = _ref.listen(connectedClientProvider, (_, next) {
      // D1：`connectedClientProvider` 一有结果就记一笔（真机「连不上」先看这条）。
      diag(
        'conn',
        'client changed',
        'loading=${next.isLoading} hasError=${next.hasError} hasValue=${next.hasValue}',
      );
      // **不要在 microtask 里 `_ref.read`**：这里就地读、就地捕获。
      final host = _ref.read(activeHostProvider);
      if (host == null) {
        diag('conn', 'client changed but no host (ignored)');
        return;
      }
      if (next.isLoading) {
        _apply(Connecting(host));
      } else if (next.hasError) {
        _apply(ConnectionFailed(host, next.error!, next.stackTrace ?? StackTrace.current));
      } else if (next.hasValue && next.value != null) {
        _apply(Connected(host, next.value!));
      }
    });
  }

  final Ref _ref;
  late final ProviderSubscription<HostProfile?> _sub1;
  late final ProviderSubscription<AsyncValue<dsh.DshClient?>> _sub2;

  /// 把新状态**推迟一个 microtask**再写进去。
  ///
  /// ## 为什么不能直接在监听回调里 `state = …`
  ///
  /// `_ref.listen` 的回调可能发生在 Riverpod 的 flush 期间 —— 也就是
  /// **widget 树正在构建**的时候（0.1.11 真机 debug 包实锤：
  /// `Tried to modify a provider while the widget tree was building`，
  /// 栈帧指向本类第 105 行的 `Connected(...)` 赋值）。
  /// Riverpod 的 `_debugCanModifyProviders` 会在这时直接抛断言：
  /// debug 包硬中断（整个「主机设置」流程就断在这里），release 包断言被编掉
  /// 所以不崩、但状态迁移时序同样错乱。
  ///
  /// 修法就是 Riverpod 官方推荐的标准做法：`Future.microtask` 推迟到本轮
  /// flush / build 结束之后。microtask 在当前事件循环末尾、下一帧之前执行，
  /// 所以 UI 看到的状态变化时机基本不变（不会多等一帧）。
  ///
  /// 注意 [value] 是调用方**就地算好**的：闭包里不能再 `_ref.read` —— 那时
  /// provider 可能已经被重建 / 已销毁。
  void _apply(ConnectionState value) {
    Future<void>.microtask(() {
      // 页面 / provider 已经销毁：丢掉这次迁移（`state=` 在 dispose 后会抛）。
      if (!mounted) {
        diag('conn', 'skip (disposed)', value.runtimeType.toString());
        return;
      }
      if (identical(state, value)) return;
      final String from = state.runtimeType.toString();
      if (value is ConnectionFailed) {
        diag('conn', 'state', '$from → ConnectionFailed(${value.error.runtimeType})');
      } else {
        diag('conn', 'state', '$from → ${value.runtimeType}');
      }
      state = value;
    });
  }

  /// 重连（连接失败后用户点「重试」）。
  void reconnect() => _ref.invalidate(connectedClientProvider);

  @override
  void dispose() {
    _sub1.close();
    _sub2.close();
    super.dispose();
  }
}

/// 冷启动：恢复上次激活的主机（有则连，无则停留 NoHost）。
/// 在 `main.dart` 里 `ProviderScope` 建好后调用一次。
Future<void> bootstrapActiveHost(WidgetRef ref) async {
  await ref.read(hostRepositoryProvider.future);
  await ref.read(activeHostProvider.notifier).restore();
}
