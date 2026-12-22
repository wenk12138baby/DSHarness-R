import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_exceptions.dart';
import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/api/session_search.dart';

SessionSummary summary(String id, String title, {int updatedAt = 1000, bool blank = false}) => SessionSummary(
  id: id,
  title: title,
  updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedAt),
  workspaceId: 'w1',
  blank: blank,
);

WorkspaceSummary workspace(String id, List<SessionSummary> sessions) =>
    WorkspaceSummary(id: id, title: id, sessions: sessions);

void main() {
  group('searchSessions', () {
    final tree = [
      workspace('w1', [
        summary('s1', 'DSH Android 开发', updatedAt: 3000),
        summary('s2', 'dsh打包', updatedAt: 4000),
        summary('s3', 'Flutter 侧边栏', updatedAt: 2000),
      ]),
      workspace('w2', [
        summary('s4', 'Android 复习', updatedAt: 5000),
      ]),
    ];

    test('按标题包含匹配，不区分大小写', () {
      final hits = searchSessions(tree, 'dsh');
      expect(hits.map((s) => s.id), ['s2', 's1'], reason: '最新更新优先');
    });

    test('跨工作区搜，结果合并', () {
      final hits = searchSessions(tree, 'ANDROID');
      expect(hits.map((s) => s.id), ['s4', 's1']);
    });

    test('空查询返回空（官方 q === "" 的语义）', () {
      expect(searchSessions(tree, ''), isEmpty);
      expect(searchSessions(tree, '   '), isEmpty);
    });

    test('查询前后白空格被裁掉', () {
      expect(searchSessions(tree, '  flutter  ').map((s) => s.id), ['s3']);
    });

    test('没有匹配时返回空', () {
      expect(searchSessions(tree, '不存在的词'), isEmpty);
    });

    test('blank 会话不参与匹配（标题按语言渲染，官方同样排除）', () {
      final withBlank = [
        workspace('w1', [summary('b1', '新会话', blank: true), summary('s1', '新会话记录')]),
      ];
      expect(searchSessions(withBlank, '新会话').map((s) => s.id), ['s1']);
    });

    test('同一会话在多处出现时只返回一次', () {
      final duplicated = [
        workspace('w1', [summary('s1', '重复会话', updatedAt: 1000)]),
        workspace('w2', [summary('s1', '重复会话', updatedAt: 1000)]),
      ];
      expect(searchSessions(duplicated, '重复').map((s) => s.id), ['s1']);
    });

    test('大小写混排标题也能被小写查询命中', () {
      final mixed = [
        workspace('w1', [summary('s1', 'DeepSeek HARNESS R')]),
      ];
      expect(searchSessions(mixed, 'harness').map((s) => s.id), ['s1']);
    });

    test('空树返回空', () {
      expect(searchSessions(const [], 'x'), isEmpty);
    });
  });

  group('SessionSearchRepository.isUnavailable', () {
    test('gateway/internal（stock Host 关掉全文索引）算不可用', () {
      expect(
        SessionSearchRepository.isUnavailable(
          const ApiRemoteException('disabled', 'gateway/internal'),
        ),
        isTrue,
      );
    });

    test('其他错误不算不可用', () {
      expect(
        SessionSearchRepository.isUnavailable(
          const ApiRemoteException('bad request', 'gateway/bad-request'),
        ),
        isFalse,
      );
      expect(SessionSearchRepository.isUnavailable(StateError('x')), isFalse);
    });
  });
}
