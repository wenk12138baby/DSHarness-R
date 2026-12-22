/// 侧边栏会话搜索。
///
/// ## 官方搜什么
///
/// 官方 Web 侧边栏（`dsh-client-ui-workspace/src/client/tree.ts:534-621` 的
/// `deriveSearchResults`）是「本地元数据 + Host 全文」两段拼起来的：
///
/// * **本地段**（`:561-573`）对每个可见会话做三路 `toLowerCase().includes(q)`：
///   会话标题 `sessionTitle(summary)`、所属工作区标题、以及 `session.id`；
///   blank 占位会话永不参与（它的标题是按语言渲染的，匹配它会把搜索绑到某种语言上）。
/// * **内容段**（`:583-590`）把 Host 的 `session/search` 结果并进来，带
///   `snippet`（纯文本、空白归一、≤240 code point）。
/// * 仅 `session.search` 有长度上限（500 UTF-16 code units，见
///   `WorkspaceBrowser.tsx:50-56`），空查询返回空。
///
/// ## Host 的全文搜索是 opt-in
///
/// `session/search` 由 `session-query-sqlite` 提供，stock `dsh web` 配置成
/// `openAt: never`（`dsh-base/cordis.patch.yml:150-152`、
/// `dsh-web-app/cordis.patch.yml:35-39`），调用会失败
/// `gateway/internal`（"session search is disabled ..."）。`dsh_client` 的
/// `searchSessionsPage()` 文档也写明了这一点（`session_api.dart:400-409`）。
///
/// 因此：
/// * [searchSessions] 是**纯本地**过滤（只按标题，不区分大小写）——和官方本地段
///   的标题一路等价，永远可用；
/// * [SessionSearchRepository.searchRemote] 走 `session/search`，Host 没开索引时
///   抛 `gateway/internal`，UI 应把它当「不可用」吞掉（[SessionSearchRepository.isUnavailable]）。
///   命中结果只有 sessionId + snippet，要拼成 [SessionSummary] 必须借助当前
///   工作区树，所以它接收 `workspaces`。
library;

import 'package:dsh_client/dsh_client.dart' hide SessionSummary;

import 'api_exceptions.dart';
import 'session_repository.dart';

/// 按标题包含过滤会话（不区分大小写）。
///
/// 语义与官方本地段一致但**只取标题**：工作区名与 session id 的匹配是官方
/// 为「找得到」额外加的兜底，本层不复制（B 组要更宽可以自己加）。
/// 空查询（trim 后为空）返回空列表——与官方 `deriveSearchResults`
/// `q === '' → {items: [], hasMore: false}` 一致。
///
/// 结果按「最新更新优先」排序，并保持工作区树里的去重（同一会话只出现一次）。
List<SessionSummary> searchSessions(List<WorkspaceSummary> workspaces, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const <SessionSummary>[];
  final seen = <String>{};
  final hits = <SessionSummary>[];
  for (final workspace in workspaces) {
    for (final session in workspace.sessions) {
      if (!seen.add(session.id)) continue;
      if (session.blank) continue;
      if (!session.title.toLowerCase().contains(needle)) continue;
      hits.add(session);
    }
  }
  hits.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  return hits;
}

/// 一条 Host 全文命中（`session/search` 的 `items[]`）。
typedef SessionSearchHit = ({String sessionId, String snippet});

/// `session/search` 的封装（Host 侧全文搜索）。
class SessionSearchRepository {
  SessionSearchRepository(this._client);

  final DshClient _client;

  /// `session/search` 的原始命中。
  ///
  /// 失败原样抛 [ApiException]；Host 未启用索引时是
  /// `ApiRemoteException(code: 'gateway/internal')`，用 [isUnavailable] 判断。
  Future<({List<SessionSearchHit> items, bool hasMore})> searchHits(String query) => guardApi(() async {
    final page = await _client.searchSessionsPage(query);
    return (
      items: [for (final item in page.items) (sessionId: item.sessionId, snippet: item.snippet)],
      hasMore: page.hasMore,
    );
  });

  /// 把 Host 命中映射回侧边栏的 [SessionSummary]（标题 / 时间 / 归属取自
  /// [workspaces]）。树里找不到的命中直接丢弃：没有标题的会话行没法渲染。
  ///
  /// stock Host 上该接口不可用（见库文档），调用方应捕获 [isUnavailable]。
  Future<List<SessionSummary>> searchRemote(
    String query, {
    List<WorkspaceSummary> workspaces = const <WorkspaceSummary>[],
  }) => guardApi(() async {
    final page = await searchHits(query);
    final byId = <String, SessionSummary>{
      for (final workspace in workspaces)
        for (final session in workspace.sessions) session.id: session,
    };
    return [
      for (final hit in page.items) ?byId[hit.sessionId],
    ];
  });

  /// 这次失败是不是「Host 没开全文索引」（`session/search` 关闭）。
  static bool isUnavailable(Object error) =>
      error is ApiRemoteException &&
      (error.code == 'gateway/internal' || error.code == 'gateway/not-found' || error.code == 'unavailable');
}
