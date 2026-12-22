import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_exceptions.dart';
import 'package:deepseek_harness_r/api/session_repository.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> sessionRow(
  String id, {
  String? title,
  int updatedAt = 1000,
  bool running = false,
  bool blank = false,
  String? origin,
  String? cwd,
}) => {
  'sessionId': id,
  'updatedAt': updatedAt,
  'running': running,
  'blank': blank,
  'agentAvailable': true,
  'origin': ?origin,
  'cwd': ?cwd,
  'projections': {
    'kind': 'cached',
    if (title != null) 'values': {'title': title},
  },
};

Map<String, Object?> workspace(String id, String title, List<String> sessionIds) => {
  'workspaceId': id,
  'path': '/workspace/project',
  'title': title,
  'sessionIds': sessionIds,
};

/// 一个只会应答 `session/list` 的假 Host，`workspace/follow` 由测试手动推帧。
class FakeSidebarHost {
  FakeSidebarHost({this.rows = const [], this.listError});

  List<Map<String, Object?>> rows;
  Object? listError;
  final List<Map<String, Object?>> rpcCalls = [];

  /// `session/rename` 收到的 (sessionId, title)。
  final List<(String, String)> renames = [];

  Future<Map<String, Object?>> call(String endpoint, Map<String, Object?> args) async {
    rpcCalls.add({'endpoint': endpoint, 'args': args});
    switch (endpoint) {
      case 'session/list':
        final error = listError;
        if (error != null) throw error;
        return {
          'ok': true,
          'value': {'items': rows},
        };
      case 'session/rename':
        final request = (args['request'] as Map).cast<String, Object?>();
        final sessionId = request['sessionId']! as String;
        final title = request['title']! as String;
        renames.add((sessionId, title));
        return {
          'ok': true,
          'value': {'title': title},
        };
      default:
        return {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no handler for $endpoint', 'details': <String, Object?>{}},
        };
    }
  }
}

/// 建连并把 `workspace/follow` 的 open 句柄抓出来。
Future<(DshClient, FakeCarrier, _FollowHandle)> connectSidebar(FakeSidebarHost host) async {
  final follow = _FollowHandle();
  final carrier = FakeCarrier(
    onCall: host.call,
    onOpen: (stream) {
      if (stream.endpoint == 'workspace/follow') follow.attach(stream);
    },
  );
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  return (client, carrier, follow);
}

class _FollowHandle {
  final List<FakeStream> _streams = [];
  final _ready = Completer<void>();

  void attach(FakeStream stream) {
    _streams.add(stream);
    if (!_ready.isCompleted) _ready.complete();
  }

  Future<void> get opened => _ready.future;

  /// 每个订阅者（每个 `watchWorkspaces()` 都会开一条 `workspace/follow`）。
  int get subscriptions => _streams.length;

  void baseline({required List<Map<String, Object?>> workspaces, List<String> archived = const [], List<String> pinned = const []}) {
    for (final stream in _streams) {
      stream.item({
        'type': 'baseline',
        'value': {
          'items': workspaces,
          'archivedSessionIds': archived,
          'pinnedSessionIds': pinned,
        },
      });
    }
  }

  void frame(Map<String, Object?> value) {
    for (final stream in _streams) {
      stream.item(value);
    }
  }
}


/// 等 [updates] 里出现满足 [predicate] 的一帧（按时间从新到旧找）。
Future<List<WorkspaceSummary>> waitForUpdate(
  List<List<WorkspaceSummary>> updates,
  bool Function(List<WorkspaceSummary> tree) predicate, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    for (final tree in updates.reversed) {
      if (predicate(tree)) return tree;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('${reason ?? 'condition'} not met after ${updates.length} updates');
}

void main() {
  group('会话列表映射', () {
    test('工作区树按归属分组，未归属的进「未分组」', () async {
      final host = FakeSidebarHost(
        rows: [
          sessionRow('s1', title: 'DSH Android 开发', updatedAt: 5000),
          sessionRow('s2', title: 'dsh打包', updatedAt: 4000),
          sessionRow('s3', title: '散会话', updatedAt: 3000),
        ],
      );
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);

      final before = await waitForUpdate(updates, (tree) => tree.length == 1, reason: '首帧快照');
      expect(host.rpcCalls.first['endpoint'], 'session/list');
      // session/list 阶段还没有工作区基线：全部落到「未分组」。
      expect(before.single.id, WorkspaceSummary.ungroupedWorkspaceId);
      expect(before.single.sessions.map((s) => s.id), ['s1', 's2', 's3']);

      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', '项目工作区', ['s1', 's2'])]);
      final after = await waitForUpdate(updates, (tree) => tree.first.id == 'w1', reason: '工作区基线');
      expect(after.map((w) => w.id), ['w1', WorkspaceSummary.ungroupedWorkspaceId]);
      expect(after.first.title, '项目工作区');
      expect(after.first.sessions.map((s) => s.title), ['DSH Android 开发', 'dsh打包']);
      expect(after.last.sessions.map((s) => s.id), ['s3']);
    });

    test('标题缺失时回退，blank 显示「新会话」', () async {
      final host = FakeSidebarHost(
        rows: [
          sessionRow('abcdefghijkl', updatedAt: 3000),
          sessionRow('blank-one', blank: true, updatedAt: 2000),
        ],
      );
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final tree = await repository.refresh();
      expect(tree.single.sessions.map((s) => s.title), ['abcdefgh', '新会话']);
    });

    test('applyTitlesFromDom：DOM 抓到的标题回填，侧栏显示汉字（0.2.3）', () async {
      final host = FakeSidebarHost(
        rows: [sessionRow('s1', title: '', updatedAt: 2000)], // title 空 → 回退 sessionId
      );
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final trees = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(trees.add);
      addTearDown(sub.cancel);
      await repository.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      // 未回填前：显示 sessionId 前 8 位（根因现象）。
      expect(trees.last.single.sessions.single.title, 's1');

      // DOM 回填标题（LLM 生成的「你好测试」）。
      repository.applyTitlesFromDom({'s1': '你好测试'});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(trees.last.single.sessions.single.title, '你好测试');

      // 幂等：相同标题不重复 emit；空串/占位文案忽略。
      repository.applyTitlesFromDom({'s1': '你好测试', 's2': '', 's3': '新会话'});
      expect(trees.last.single.sessions.single.title, '你好测试');
    });

    test('markEngaged 清 blank：切走时会话不再被 blank 规则隐藏（0.2.2）', () async {
      final host = FakeSidebarHost(
        rows: [sessionRow('blank-one', blank: true, updatedAt: 2000)],
      );
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      // 用 watchWorkspaces 流观察（与真实侧栏一致）；refresh() 会从 Host 重拉
      // 覆盖本地修改，不能用来验证本地 engaged 翻转。
      final trees = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(trees.add);
      addTearDown(sub.cancel);
      await repository.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 30)); // 等 async* 首帧。
      expect(trees.last.single.sessions.single.blank, isTrue);

      // 用户从该会话切走：本地先清 blank（照官方 engaged）。
      repository.markEngaged('blank-one');
      await Future<void>.delayed(const Duration(milliseconds: 30)); // 等 async* 转发。
      expect(trees.last.single.sessions.single.blank, isFalse);
      // 幂等：重复调用不抛、不改变。
      repository.markEngaged('blank-one');
      // 不存在的 id 也不抛。
      repository.markEngaged('unknown');
    });

    test('归档与子会话默认隐藏，可通过选项打开', () async {
      final rows = [
        sessionRow('live', title: '正常', updatedAt: 3000),
        sessionRow('archived', title: '归档的', updatedAt: 2000),
        sessionRow('child', title: '子智能体', updatedAt: 1000, origin: 'subagent'),
      ];
      final host = FakeSidebarHost(rows: rows);
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await waitForUpdate(updates, (tree) => tree.isNotEmpty, reason: '首帧');
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(
        workspaces: [workspace('w1', 'W', ['live', 'archived', 'child'])],
        archived: ['archived'],
      );
      final tree = await waitForUpdate(updates, (tree) => tree.single.id == 'w1', reason: '基线');
      expect(tree.single.sessions.map((s) => s.id), ['live']);

      final openRepository = SessionRepository(
        client,
        options: const SessionRepositoryOptions(includeArchived: true, includeSubagents: true),
      );
      addTearDown(openRepository.dispose);
      final openUpdates = <List<WorkspaceSummary>>[];
      final openSub = openRepository.watchWorkspaces().listen(openUpdates.add);
      addTearDown(openSub.cancel);
      await waitForUpdate(openUpdates, (tree) => tree.isNotEmpty, reason: '开放选项的首帧');
      follow.baseline(
        workspaces: [workspace('w1', 'W', ['live', 'archived', 'child'])],
        archived: ['archived'],
      );
      final everything = await waitForUpdate(
        openUpdates,
        (tree) => tree.single.id == 'w1' && tree.single.sessions.length == 3,
        reason: '含归档与子会话',
      );
      expect(everything.single.sessions.map((s) => s.id), ['live', 'archived', 'child']);
      expect(everything.single.sessions.firstWhere((s) => s.id == 'archived').archived, isTrue);
      expect(everything.single.sessions.firstWhere((s) => s.id == 'child').isSubagent, isTrue);
    });

    test('manual 排序按工作区 sessionIds 顺序', () async {
      final host = FakeSidebarHost(
        rows: [
          sessionRow('a', title: 'A', updatedAt: 100),
          sessionRow('b', title: 'B', updatedAt: 900),
        ],
      );
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(
        client,
        options: const SessionRepositoryOptions(order: SessionOrder.manual),
      );
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await waitForUpdate(updates, (tree) => tree.isNotEmpty, reason: '首帧');
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', 'W', ['a', 'b'])]);
      final tree = await waitForUpdate(updates, (tree) => tree.single.id == 'w1', reason: '基线');
      expect(tree.single.sessions.map((s) => s.id), ['a', 'b'], reason: '手动顺序优先于 updatedAt');
    });
  });

  group(r'$events 增量', () {
    test('added / status / activity 就地修正会话行', () async {
      final host = FakeSidebarHost(rows: [sessionRow('s1', title: '旧标题', updatedAt: 1000)]);
      final (client, carrier, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', 'W', ['s1'])]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      carrier.link!.event({
        'type': 'emit',
        'event': 'api-session/added',
        'args': [sessionRow('s2', title: '新会话', updatedAt: 2000)],
      });
      carrier.link!.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', true],
      });
      carrier.link!.event({
        'type': 'emit',
        'event': 'api-session/activity',
        'args': ['s1', 9999],
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final last = updates.last;
      final all = last.expand((w) => w.sessions).toList();
      expect(all.map((s) => s.id), containsAll(['s1', 's2']));
      final s1 = all.firstWhere((s) => s.id == 's1');
      expect(s1.running, isTrue);
      expect(s1.updatedAt, DateTime.fromMillisecondsSinceEpoch(9999));
      // s2 没被工作区登记，落进「未分组」。
      expect(last.last.id, WorkspaceSummary.ungroupedWorkspaceId);
      expect(last.last.sessions.single.id, 's2');
    });

    test('removed 同时从工作区子列表里摘掉', () async {
      final host = FakeSidebarHost(
        rows: [
          sessionRow('s1', title: 'A', updatedAt: 2000),
          sessionRow('s2', title: 'B', updatedAt: 1000),
        ],
      );
      final (client, carrier, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', 'W', ['s1', 's2'])]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      carrier.link!.event({
        'type': 'emit',
        'event': 'api-session/removed',
        'args': ['s1'],
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(updates.last.single.sessions.map((s) => s.id), ['s2']);
    });
  });

  group('workspace/follow 帧', () {
    test('置顶会话排到最前（图钉显示且立刻重排，0.2.2）', () async {
      // 官方 pinnedSessionIds 是「最近置顶排最前」的有序数组；之前用 Set 丢序、
      // _sort 不读 pinned，导致图钉显示但顺序不变。锁住修法。
      final host = FakeSidebarHost(
        rows: [
          sessionRow('s1', title: 'A', updatedAt: 2000),
          sessionRow('s2', title: 'B', updatedAt: 1000),
        ],
      );
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', '一号', ['s1', 's2'])]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 默认按 updatedAt：s1(2000) 在前。
      expect(
        updates.last.firstWhere((w) => w.id == 'w1').sessions.map((s) => s.id),
        ['s1', 's2'],
      );

      // 置顶 s2（时间更早）→ 应立刻排到最前，且图钉为真。
      follow.frame({'type': 'pinned', 'pinnedSessionIds': ['s2']});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final pinnedFirst = updates.last.firstWhere((w) => w.id == 'w1').sessions;
      expect(pinnedFirst.map((s) => s.id), ['s2', 's1']);
      expect(pinnedFirst.firstWhere((s) => s.id == 's2').pinned, isTrue);
    });

    test('upsert / remove / order / archived / pinned 都能合并', () async {
      final host = FakeSidebarHost(
        rows: [
          sessionRow('s1', title: 'A', updatedAt: 2000),
          sessionRow('s2', title: 'B', updatedAt: 1000),
        ],
      );
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(
        client,
        options: const SessionRepositoryOptions(includeArchived: true),
      );
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', '一号', ['s1', 's2'])]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      follow.frame({'type': 'upsert', 'workspace': workspace('w2', '二号', <String>[])});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(updates.last.map((w) => w.title), ['一号', '二号']);

      follow.frame({
        'type': 'order',
        'workspaceIds': ['w2', 'w1'],
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(updates.last.map((w) => w.title), ['二号', '一号']);

      follow.frame({'type': 'archived', 'archivedSessionIds': ['s1']});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        updates.last.firstWhere((w) => w.id == 'w1').sessions.map((s) => s.id),
        ['s1', 's2'],
        reason: 'includeArchived 打开时仍列出，但标记 archived',
      );
      expect(
        updates.last.firstWhere((w) => w.id == 'w1').sessions.first.archived,
        isTrue,
      );

      follow.frame({'type': 'pinned', 'pinnedSessionIds': ['s2']});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        updates.last.firstWhere((w) => w.id == 'w1').sessions.firstWhere((s) => s.id == 's2').pinned,
        isTrue,
      );

      follow.frame({'type': 'remove', 'workspaceId': 'w1'});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      // 工作区没了，但会话本身还在：它们落进「未分组」。
      expect(updates.last.map((w) => w.id), ['w2', WorkspaceSummary.ungroupedWorkspaceId]);
      expect(
        updates.last.last.sessions.map((s) => s.id),
        // s2 仍置顶（置顶优先于 updatedAt），未分组里也应排在前。
        ['s2', 's1'],
        reason: 'includeArchived 打开时归档会话仍在',
      );
    });

    test('未知 replace 帧按完整快照处理', () async {
      final host = FakeSidebarHost(rows: [sessionRow('s1', title: 'A', updatedAt: 2000)]);
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', '旧', ['s1'])]);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      follow.frame({
        'type': 'replace',
        'value': {
          'items': [workspace('w9', '改朝换代', ['s1'])],
          'archivedSessionIds': <String>[],
          'pinnedSessionIds': <String>[],
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(updates.last.single.id, 'w9');
      expect(updates.last.single.title, '改朝换代');
    });
  });

  group('命令', () {
    test('createSession 传 workspaceId 并回读列表', () async {
      final host = FakeSidebarHost(rows: [sessionRow('new1', title: '新会话', updatedAt: 5000)]);
      final (client, carrier, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      // 覆写 session/create；已有 onCall 只处理 session/list。
      final original = host.call;
      final calls = <Map<String, Object?>>[];
      final carrier2 = FakeCarrier(
        onCall: (endpoint, args) async {
          calls.add({'endpoint': endpoint, 'args': args});
          if (endpoint == 'session/create') {
            return {
              'ok': true,
              'value': {'sessionId': 'new1', 'agentPreset': null},
            };
          }
          return original(endpoint, args);
        },
      );
      final client2 = await DshClient.connectCarrier(carrier2, muxOptions: fastMux);
      addTearDown(client2.close);
      final repository2 = SessionRepository(client2);
      addTearDown(repository2.dispose);

      final id = await repository2.createSession(workspaceId: 'w1');
      expect(id, 'new1');
      final create = calls.firstWhere((c) => c['endpoint'] == 'session/create');
      expect((create['args'] as Map)['request'], containsPair('workspaceId', 'w1'));
      expect(carrier2, isNotNull);
    });

    test('createSession 带 title 时补一次 session/rename', () async {
      final calls = <Map<String, Object?>>[];
      final carrier = FakeCarrier(
        onCall: (endpoint, args) async {
          calls.add({'endpoint': endpoint, 'args': args});
          return switch (endpoint) {
            'session/create' => {
              'ok': true,
              'value': {'sessionId': 'x1', 'agentPreset': null},
            },
            'session/rename' => {
              'ok': true,
              'value': {'title': '我的标题'},
            },
            'session/list' => {
              'ok': true,
              'value': {'items': <Object?>[]},
            },
            _ => {
              'ok': false,
              'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
            },
          };
        },
      );
      final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      await repository.createSession(title: '我的标题');
      expect(calls.map((c) => c['endpoint']), containsAllInOrder(['session/create', 'session/rename']));
    });

    test('renameSession 立即在树里生效（本地回声，不必等 session/list 刷新）', () async {
      final host = FakeSidebarHost(rows: [sessionRow('s1', title: '旧', updatedAt: 1000)]);
      final (client, _, follow) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      final updates = <List<WorkspaceSummary>>[];
      final sub = repository.watchWorkspaces().listen(updates.add);
      addTearDown(sub.cancel);
      await waitForUpdate(updates, (tree) => tree.isNotEmpty, reason: '首帧');
      await follow.opened.timeout(const Duration(seconds: 5));
      follow.baseline(workspaces: [workspace('w1', 'W', ['s1'])]);
      await waitForUpdate(updates, (tree) => tree.first.id == 'w1', reason: '基线');

      await repository.renameSession('s1', '新');
      expect(host.renames, [('s1', '新')]);
      expect(host.rpcCalls.any((c) => c['endpoint'] == 'session/rename'), isTrue,
          reason: '走 session/rename，不退化到 workspace/rename');
      final tree = await waitForUpdate(
        updates,
        (tree) => tree.first.sessions.first.title == '新',
        reason: '本地回声',
      );
      expect(tree.first.sessions.first.title, '新');
    });

    test('renameSession 的 Host 错误映射成 ApiRemoteException', () async {
      Future<Map<String, Object?>> onCall(String endpoint, Map<String, Object?> args) async => {
            'ok': false,
            'error': {
              'code': 'session/not-found',
              'message': 'no such session',
              'details': <String, Object?>{},
            },
          };
      final carrier = FakeCarrier(onCall: onCall);
      final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);
      await expectLater(
        repository.renameSession('nope', 't'),
        throwsA(isA<ApiRemoteException>().having((e) => e.code, 'code', 'session/not-found')),
      );
    });

    test('deleteSession 透传 deleteSessionPermanently 的错误', () async {
      final host = FakeSidebarHost(rows: [sessionRow('s1', title: 'A', updatedAt: 1000)]);
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);

      // FakeCarrier 不是 HTTP carrier，deleteSessionPermanently 会抛
      // DshRemoteException('unavailable')。
      await expectLater(
        repository.deleteSession('s1'),
        throwsA(isA<ApiRemoteException>().having((e) => e.code, 'code', 'unavailable')),
      );
    });

    test('supportsDeletion 在非 HTTP carrier 上返回 false 而不是抛错', () async {
      final host = FakeSidebarHost();
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);
      expect(await repository.supportsDeletion(), isFalse);
    });

    test('activateSession 在假 Host 上返回 false（不在激活白名单）', () async {
      final host = FakeSidebarHost(rows: [sessionRow('s1', title: 'A', updatedAt: 1000)]);
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);
      expect(await repository.activateSession('s1'), isFalse);
    });
  });

  group('错误映射', () {
    test('session/list 失败映射成 ApiException 而不是 DshException', () async {
      final host = FakeSidebarHost(listError: const DshHttpException(401, 'no cookie'));
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);
      await expectLater(repository.refresh(), throwsA(isA<ApiAuthException>()));
    });

    test('本层异常类型仍然是 ApiException 家族', () async {
      final host = FakeSidebarHost(listError: const DshTransportException('down'));
      final (client, _, _) = await connectSidebar(host);
      addTearDown(client.close);
      final repository = SessionRepository(client);
      addTearDown(repository.dispose);
      await expectLater(
        repository.refresh(),
        throwsA(allOf(isA<ApiNetworkException>(), isA<ApiException>())),
      );
    });
  });
}
