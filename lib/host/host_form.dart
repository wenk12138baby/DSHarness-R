/// 新建 / 编辑主机表单的纯校验与解析函数（不依赖 Flutter，便于单测）。
///
/// 表单字段（用户 2026-11-27 定）：名称 / 地址 / 端口 / 令牌（选填）/ 访问链接（可选）。
/// 「访问链接」是给 fnOS 用户的快捷入口：粘贴桌面复制的整条
/// `http://192.0.2.12:3080/__access?access_token=xxx`，自动拆成地址 + 端口 + 令牌，
/// 用户不用自己分辨 access_token 和 launch token。
library;

/// 各字段的错误文案；`null` 表示该字段合法。
class HostFormValidation {
  const HostFormValidation({
    this.nameError,
    this.addressError,
    this.portError,
    this.tokenError,
    this.accessLinkError,
  });

  final String? nameError;
  final String? addressError;
  final String? portError;
  final String? tokenError;
  final String? accessLinkError;

  bool get isValid =>
      nameError == null &&
      addressError == null &&
      portError == null &&
      tokenError == null &&
      accessLinkError == null;

  @override
  String toString() =>
      'HostFormValidation(name: $nameError, address: $addressError, port: $portError, '
      'token: $tokenError, accessLink: $accessLinkError)';
}

/// 「访问链接」解析结果。
class AccessLink {
  const AccessLink({required this.baseUri, required this.token, this.isFnosEntry = false});

  /// 去掉 `/__access` 与 query 后的基地址（含端口与挂载路径）。
  final Uri baseUri;

  /// 令牌：`access_token=`（fnOS）或 `token=`（原生 dsh web）的值。
  final String token;

  /// 是否是 fnOS 网关的令牌入口（`/__access?access_token=`）。
  final bool isFnosEntry;
}

/// 解析「访问链接」。
///
/// 接受：
/// - `http(s)://host[:port]/__access?access_token=XXX`（fnOS 网关，桌面复制的格式）
/// - `http(s)://host[:port]/?token=XXX`（原生 dsh web 启动时打印的格式）
/// - `http(s)://host[:port]/`（裸地址，没令牌；令牌字段留空）
///
/// 非 http(s)、没有 host、带 userinfo → 返回 null（表单显示 [accessLinkErrorFor] 的文案）。
AccessLink? tryParseAccessLink(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  final withScheme = text.contains('://') ? text : 'http://$text';
  final uri = Uri.tryParse(withScheme);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) return null;

  var path = uri.path;
  // fnOS 令牌入口：剥掉末尾的 `/__access`
  var isFnos = false;
  if (path.endsWith('/__access')) {
    path = path.substring(0, path.length - '/__access'.length);
    isFnos = true;
  }
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path == '/') path = '';

  final token = uri.queryParameters['access_token'] ?? uri.queryParameters['token'] ?? '';
  return AccessLink(
    baseUri: Uri(scheme: uri.scheme, host: uri.host, port: uri.port, path: path),
    token: token.trim(),
    isFnosEntry: isFnos,
  );
}

/// 把 base URI 拆成「地址」和「端口」两个输入框的初值。
///
/// **https 必须把 scheme 写进地址框**：`tryParseBaseUri` 对没有 scheme 的输入
/// 一律补 `http://`，如果把 `https://nas.local` 只回填成 `nas.local`，用户
/// 点一下保存就会把一台 HTTPS 主机静默降级成 HTTP（连不上，且报错莫名其妙）。
/// http 是默认值，省略不写。
({String address, String port}) splitBaseUri(Uri uri) {
  final isDefaultPort = (uri.scheme == 'http' && uri.port == 80) || (uri.scheme == 'https' && uri.port == 443);
  final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host; // IPv6 字面量
  final schemePrefix = uri.scheme == 'https' ? 'https://' : '';
  return (address: '$schemePrefix$host${uri.path}', port: isDefaultPort ? '' : '${uri.port}');
}

/// 把用户输入解析成 base URI；非法返回 null。
///
/// [address] 可以是 `192.0.2.12` / `nas.local` / `192.0.2.12/dsh`（含挂载路径）/
/// `http://192.0.2.12`（带了 scheme 也认）。没有 scheme 时自动补 `http://`。
/// [port] 可空；空则用 scheme 默认端口。
///
/// 规则：只接受 http/https；必须有 host；不接受 userinfo、query、fragment；末尾 `/` 去掉。
Uri? tryParseBaseUri(String address, {String? port}) {
  final text = address.trim();
  if (text.isEmpty) return null;

  final withScheme = text.contains('://') ? text : 'http://$text';
  final uri = Uri.tryParse(withScheme);
  if (uri == null) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty) return null;
  if (uri.hasQuery || uri.hasFragment) return null;

  var effectivePort = uri.port;
  final portText = port?.trim() ?? '';
  if (portText.isNotEmpty) {
    final parsed = int.tryParse(portText);
    if (parsed == null || parsed < 1 || parsed > 65535) return null;
    effectivePort = parsed;
  }

  var path = uri.path;
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path == '/') path = '';
  return Uri(scheme: uri.scheme, host: uri.host, port: effectivePort, path: path);
}

/// 校验全部字段。返回值只给文案，**不抛异常**。
///
/// [accessLink] 非空时优先用它（表单会先把链接拆进地址/端口/令牌再校验，所以通常
/// 此时三个字段已填好）；这里只校验链接本身合不合法。
HostFormValidation validate({
  required String name,
  required String address,
  String? port,
  String? token,
  String? accessLink,
}) {
  final link = accessLink?.trim() ?? '';
  return HostFormValidation(
    nameError: _validateName(name),
    addressError: _validateAddress(address),
    portError: _validatePort(port),
    tokenError: _validateToken(token),
    accessLinkError: link.isEmpty ? null : (tryParseAccessLink(link) == null ? accessLinkErrorFor(link) : null),
  );
}

String? _validateName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '请填写名称';
  if (trimmed.length > 40) return '名称不能超过 40 个字符';
  return null;
}

String? _validateAddress(String address) {
  final text = address.trim();
  if (text.isEmpty) return '请填写地址';
  // 地址框里只看 host/path，端口另算：先按默认端口试一次
  final uri = tryParseBaseUri(text);
  if (uri == null) return _addressErrorFor(text);
  return null;
}

String? _validatePort(String? port) {
  final text = port?.trim() ?? '';
  if (text.isEmpty) return null;
  final parsed = int.tryParse(text);
  if (parsed == null) return '端口必须是数字';
  if (parsed < 1 || parsed > 65535) return '端口范围 1–65535';
  return null;
}

String? _validateToken(String? token) {
  if (token == null) return null;
  final trimmed = token.trim();
  if (trimmed.isEmpty) return null;
  if (RegExp(r'\s').hasMatch(trimmed)) return '令牌不能包含空格或换行';
  return null;
}

String accessLinkErrorFor(String link) {
  final text = link.trim();
  final withScheme = text.contains('://') ? text : 'http://$text';
  final uri = Uri.tryParse(withScheme);
  if (uri == null) return '访问链接格式不正确';
  if (uri.scheme != 'http' && uri.scheme != 'https') return '访问链接只支持 http:// 或 https://';
  if (uri.host.isEmpty) return '访问链接缺少主机名或 IP';
  if (uri.userInfo.isNotEmpty) return '访问链接里不能包含用户名或密码';
  if (uri.hasFragment) return '访问链接不能带 # 片段';
  return '访问链接格式不正确';
}

String _addressErrorFor(String address) {
  final text = address.trim();
  final withScheme = text.contains('://') ? text : 'http://$text';
  final uri = Uri.tryParse(withScheme);
  if (uri == null) return '地址格式不正确';
  if (uri.scheme != 'http' && uri.scheme != 'https') return '只支持 http:// 或 https://';
  if (uri.host.isEmpty) return '地址缺少主机名或 IP';
  if (uri.userInfo.isNotEmpty) return '地址里不能包含用户名或密码';
  if (uri.hasQuery || uri.hasFragment) return '地址不能带 ? 或 #，令牌请填到「令牌」或「访问链接」';
  return '地址格式不正确';
}
