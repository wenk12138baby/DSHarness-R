/// F5：`visibleWorkspaceTree` 的纯函数约束。
///
/// 规则照抄官方 `dsh-client-ui-workspace/src/client/tree.ts:224-243`
/// 的 `sessionVisible()`：
/// ```ts
/// if (session.blank && session.id !== current) return false
/// ```
/// 官方**不删也不归档** blank 会话，只在派生侧栏树时把它过滤掉（详见
/// `lib/sidebar/session_visibility.dart` 的文件头）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/sidebar/session_visibility.dart';

WorkspaceSummary workspaceOf(String id, List<SessionSummary> sessions) =>
    WorkspaceSummary(id: id, title: id, sessions: sessions);

SessionSummary sessionOf(String id, {bool blank = false, String title = '会话'}) => SessionSummary(
  id: id,
  title: blank ? '新会话' : title,
  updatedAt: DateTime.fromMillisecondsSinceEpoch(1000),
  workspaceId: 'ws-1',
  blank: blank,
);

void main() {
  group('visibleWorkspaceTree', () {
    test('当前会话是 blank → 保留它，其他 blank 仍然不可见', () {
      final tree = [
        workspaceOf('ws-1', [
          sessionOf('blank-current', blank: true),
          sessionOf('blank-other', blank: true),
          sessionOf('normal', title: '历史会话'),
        ]),
      ];

      final visible = visibleWorkspaceTree(tree, 'blank-current');
      expect(visible.single.sessions.map((s) => s.id), ['blank-current', 'normal']);
    });

    test('F5：切到历史会话后，原来的空会话从树里消失（不删除、不归档）', () {
      final tree = [
        workspaceOf('ws-1', [
          sessionOf('blank-1', blank: true),
          sessionOf('history', title: '历史会话'),
        ]),
      ];

      expect(
        visibleWorkspaceTree(tree, 'blank-1').single.sessions.map((s) => s.id),
        ['blank-1', 'history'],
        reason: '还在这个空会话里 → 它可见',
      );
      expect(
        visibleWorkspaceTree(tree, 'history').single.sessions.map((s) => s.id),
        ['history'],
        reason: 'F5：切走之后空会话必须从侧栏消失（官方 tree.ts:236）',
      );
    });

    test('没选会话（null / 空串 / 纯空白）→ 所有 blank 都不可见', () {
      final tree = [
        workspaceOf('ws-1', [sessionOf('blank-1', blank: true), sessionOf('normal')]),
      ];
      for (final String? current in <String?>[null, '', '   ']) {
        expect(
          visibleWorkspaceTree(tree, current).single.sessions.map((s) => s.id),
          ['normal'],
          reason: 'current = ${current ?? 'null'}',
        );
      }
    });

    test('非 blank 会话一律保留，分组与顺序不变', () {
      final tree = [
        workspaceOf('ws-1', [sessionOf('a'), sessionOf('b', blank: true), sessionOf('c')]),
        workspaceOf('ws-2', [sessionOf('d')]),
      ];

      final visible = visibleWorkspaceTree(tree, 'b');
      expect(visible.map((w) => w.id), ['ws-1', 'ws-2']);
      expect(visible.first.sessions.map((s) => s.id), ['a', 'b', 'c']);
      expect(visible.last.sessions.map((s) => s.id), ['d']);
    });

    test('组内只有 blank 且它不是当前会话 → 组保留但为空（官方也不删组）', () {
      final tree = [
        workspaceOf('ws-1', [sessionOf('blank-1', blank: true)]),
      ];

      final visible = visibleWorkspaceTree(tree, 'somewhere-else');
      expect(visible, hasLength(1));
      expect(visible.single.sessions, isEmpty);
    });

    test('不修改入参（纯函数，树是 Riverpod 的缓存值）', () {
      final tree = [
        workspaceOf('ws-1', [sessionOf('blank-1', blank: true), sessionOf('normal')]),
      ];
      visibleWorkspaceTree(tree, 'normal');
      expect(tree.single.sessions.map((s) => s.id), ['blank-1', 'normal']);
    });
  });
}
