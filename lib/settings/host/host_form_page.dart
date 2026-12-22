/// 新建 / 编辑主机的表单页。
///
/// 五字段（用户 2026-11-27 定）：名称 / 地址 / 端口 / 令牌（选填）/ 访问链接（可选）。
///
/// 「访问链接」是 fnOS 用户的快捷入口：把桌面窗口里复制到的整条
/// `http://192.0.2.12:3080/__access?access_token=xxx` 粘进来，
/// 本页自动拆成地址 + 端口 + 令牌，用户不用分辨 access_token / launch token。
///
/// ## 布局（0.1.10 / D4）
///
/// 用户反馈「除了设为默认主机外，其他都在一个卡片内」，于是页面上只剩**两张卡**：
///
/// 1. **字段卡**：五个字段（+ 仅 https 出现的「允许自签名证书」）共用一张；
///    每个字段的标题是**卡内**分组小标题（13/400 次要色，仍在输入框上方），
///    组间只用留白分隔、不画分隔线；
/// 2. **默认主机卡**：「设为默认主机」单独一张，保持开关行样式。
///
/// F7 的「标签外置」语义保留（不做 `InputDecoration.labelText`），
/// 变的只是标签从「卡外」变成「卡内分组标题」。
library;

import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../host/connection_factory.dart';
import '../../host/host_form.dart';
import '../../host/host_profile.dart';
import '../../host/host_providers.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/dsh_bottom_sheet.dart'
    show DshSheetAction, DshSheetMetrics, showDshBottomSheet, showDshNoticeSheet;
import '../widgets/settings_home.dart';
import 'host_style.dart';
import 'host_widgets.dart';

/// 探测函数签名：返回 `null` 表示通，否则是给用户看的具体失败原因。
///
/// [token] 是「表单里刚填、还没落库」的令牌：新建主机时令牌尚未写进
/// secure storage，只按 `host.id` 去读会读到 null，探测就会误报
/// 「主机需要令牌」。编辑时留空即沿用已存令牌。
typedef HostProbe = Future<String?> Function(HostProfile host, {String? token});

/// 提交前的连通性探测。
///
/// 返回 `null` 表示通；否则是给用户看的具体失败原因（「令牌无效或已过期」
/// 与「无法连接主机」是两句不同的话，用户要知道该改哪个字段）。
///
/// 默认走 [ConnectionFactory.probe]（只做形态识别，不建 mux）；测试里用
/// `overrideWithValue((host, {token}) async => null)` 顶掉，避免真实网络。
final hostProbeProvider = Provider<HostProbe>((ref) {
  return (host, {token}) async {
    final repository = await ref.read(hostRepositoryProvider.future);
    return ConnectionFactory(hosts: repository).probe(host, token: token);
  };
}, name: 'hostProbe');

/// F5：探测失败确认弹层的文案。
const String kHostProbeFailedTitle = '主机暂时连不上';
const String kHostProbeBackLabel = '返回修改';
const String kHostProbeProceedLabel = '仍然保存';

/// F5：保存失败提示的弹层标题（说明里带具体错误）。
const String kHostSaveFailedTitle = '保存失败';

/// F7：访问链接字段的 hint（用户原话：「粘贴自动识别」）。
const String kHostAccessLinkHint = '粘贴自动识别';

/// F7：地址字段的 hint（用户原话：「域名或 IP」）。
const String kHostAddressHint = '域名或 IP';

/// 新建 / 编辑主机。
///
/// [host] 为空表示新建。
class HostFormPage extends ConsumerStatefulWidget {
  const HostFormPage({super.key, this.host});

  final HostProfile? host;

  @override
  ConsumerState<HostFormPage> createState() => _HostFormPageState();
}

class _HostFormPageState extends ConsumerState<HostFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(text: widget.host?.name ?? '');
  late final TextEditingController _address;
  late final TextEditingController _port;
  final TextEditingController _token = TextEditingController();
  final TextEditingController _accessLink = TextEditingController();

  bool _allowSelfSigned = false;
  bool _makeDefault = false;
  bool _saving = false;
  bool _obscureToken = true;

  /// 「访问链接」里成功拆出了地址/端口/令牌，且之后用户没再改这三个框。
  bool _linkApplied = false;

  bool get _isEditing => widget.host != null;

  @override
  void initState() {
    super.initState();
    _allowSelfSigned = widget.host?.allowSelfSigned ?? false;
    _makeDefault = widget.host?.isDefault ?? false;
    final host = widget.host;
    final split = host == null ? (address: '', port: '') : splitBaseUri(host.baseUri);
    _address = TextEditingController(text: split.address);
    _port = TextEditingController(text: split.port);
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _port.dispose();
    _token.dispose();
    _accessLink.dispose();
    super.dispose();
  }

  /// 地址 + 端口当前解析出的 base URI（非法时 null）。
  Uri? get _baseUri => tryParseBaseUri(_address.text, port: _port.text);

  /// 地址当前是否 https（决定「允许自签名」是否出现）。
  bool get _isHttps => _baseUri?.scheme == 'https';

  /// 「访问链接」变更：解析成功就把地址/端口/令牌一并填好。
  void _onAccessLinkChanged(String raw) {
    final parsed = tryParseAccessLink(raw);
    if (parsed == null) {
      if (_linkApplied) setState(() => _linkApplied = false);
      return;
    }
    final split = splitBaseUri(parsed.baseUri);
    setState(() {
      _address.text = split.address;
      _port.text = split.port;
      if (parsed.token.isNotEmpty) _token.text = parsed.token;
      _linkApplied = true;
    });
  }

  Future<void> _submit() async {
    final result = validate(
      name: _name.text,
      address: _address.text,
      port: _port.text,
      token: _token.text,
      accessLink: _accessLink.text,
    );
    if (!result.isValid) {
      _formKey.currentState?.validate();
      return;
    }
    final baseUri = _baseUri;
    if (baseUri == null) {
      _formKey.currentState?.validate();
      return;
    }
    final name = _name.text.trim();
    final token = _token.text.trim();

    final now = DateTime.now();
    // 保存时 gatewayKind 一律保持 unknown：形态由首次 `connect()` 识别后写入，
    // 这里猜一个 kind 只会把用户锁在错误的直连分支上。
    final profile = widget.host == null
        ? HostProfile.create(
            name: name,
            baseUri: baseUri,
            hasToken: token.isNotEmpty,
            allowSelfSigned: _allowSelfSigned,
            isDefault: _makeDefault,
            now: now,
          )
        : widget.host!.copyWith(
            name: name,
            baseUri: baseUri,
            allowSelfSigned: _allowSelfSigned,
            isDefault: _makeDefault,
            lastUsedAt: now,
          );

    setState(() => _saving = true);
    try {
      // 先探一次（可跳过）：失败只提示，不阻止保存。
      String? probeError;
      try {
        probeError = await ref.read(hostProbeProvider)(profile, token: token.isEmpty ? null : token);
      } on Object catch (error) {
        probeError = '探测失败：$error';
      }
      if (probeError != null && mounted) {
        // F5：确认类提示统一走底部弹层（与「退出主机登录」同一套样式）。
        final proceed = await showDshBottomSheet(
          context,
          title: kHostProbeFailedTitle,
          description: '$probeError\n\n仍要保存吗？保存后可以再回到这里修改。',
          barrierLabel: '关闭$kHostProbeFailedTitle确认',
          actions: const [
            DshSheetAction(label: kHostProbeBackLabel, value: false),
            DshSheetAction(label: kHostProbeProceedLabel, value: true, isConfirm: true),
          ],
        );
        if (proceed != true) {
          if (mounted) setState(() => _saving = false);
          return;
        }
      }

      final repository = await ref.read(hostRepositoryProvider.future);
      await repository.save(profile, token: token.isEmpty ? null : token);
      ref.invalidate(hostsProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      // F5：提示统一走底部弹层。
      await showDshNoticeSheet(context, title: kHostSaveFailedTitle, description: '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final hasStoredToken = _isEditing && (widget.host?.hasToken ?? false);
    final colors = SettingsHomeColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 页头 60 + 居中标题（与远程主机页同为「居中版页头」，只是这里
            // 有标题文字 —— 表单页不需要大标题占位）。
            _FormHeader(title: _isEditing ? '编辑主机' : '添加主机'),
            Expanded(
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.disabled,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    HostPageMetrics.pagePaddingX,
                    0,
                    HostPageMetrics.pagePaddingX,
                    HostPageMetrics.pagePaddingBottom,
                  ),
                  children: [
                    // ── 0.1.10（D4）：五字段合并进同一张卡片 ────────────────
                    //
                    // 用户反馈：「编辑主机页面除了设为默认主机外，其他都在一个
                    // 卡片内」。F7 曾把每个字段拆成「卡片外段标题 + 一张只包该
                    // 输入框的卡」，页面上并排 6 张卡，视觉上碎、也不像设置页。
                    //
                    // 现在：**五个字段共用一张卡**，字段标题（13/400 次要色）
                    // 仍在输入框**上方**（保留 F7 的「标签外置」语义 —— 不做
                    // `labelText` 那种浮在框里的标签），但它是**卡内**的分组小
                    // 标题。相邻字段之间只用卡内留白分隔，**不用分隔线**
                    // （F6 规则：只账号卡有行间分隔线）。
                    //
                    // 「允许自签名证书」开关（仅 https 出现）并入同一张卡、
                    // 作为最后一个字段组。
                    //
                    // 校验 / 探测 / 链接拆分 / 令牌留空不改 / `gatewayKind`
                    // 的逻辑一行未动，这里只是重排布局。
                    SettingsGroupCard(
                      dividerInset: HostPageMetrics.currentPaddingX,
                      children: [
                        _FormFieldGroup(
                          label: '名称',
                          first: true,
                          child: TextFormField(
                            key: const Key('host-field-name'),
                            controller: _name,
                            decoration: const InputDecoration(
                              hintText: '例如：家里的 NAS',
                            ),
                            textInputAction: TextInputAction.next,
                            validator: (_) => validate(
                              name: _name.text,
                              address: _address.text,
                              port: _port.text,
                              token: _token.text,
                              accessLink: _accessLink.text,
                            ).nameError,
                          ),
                        ),
                        _FormFieldGroup(
                          label: '访问链接（可选）',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: const Key('host-field-access-link'),
                                controller: _accessLink,
                                decoration: InputDecoration(
                                  // F7 文案：提示只留「粘贴自动识别」。
                                  hintText: kHostAccessLinkHint,
                                  helperText: '从飞牛桌面复制的整条链接，粘贴后自动识别地址、端口和令牌',
                                  helperMaxLines: 2,
                                  suffixIcon: TextButton(
                                    onPressed: () async {
                                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                                      final text = data?.text?.trim() ?? '';
                                      if (text.isEmpty) return;
                                      _accessLink.text = text;
                                      _onAccessLinkChanged(text);
                                    },
                                    child: Text(
                                      '粘贴',
                                      style: TextStyle(fontSize: DswTokens.fontSizeXxs, color: t.textSecondary),
                                    ),
                                  ),
                                ),
                                keyboardType: TextInputType.url,
                                textInputAction: TextInputAction.next,
                                onChanged: _onAccessLinkChanged,
                                validator: (_) => validate(
                                  name: _name.text,
                                  address: _address.text,
                                  port: _port.text,
                                  token: _token.text,
                                  accessLink: _accessLink.text,
                                ).accessLinkError,
                              ),
                              if (_linkApplied)
                                Padding(
                                  padding: const EdgeInsets.only(top: DswTokens.space4),
                                  child: Text(
                                    '已从访问链接识别',
                                    style: TextStyle(fontSize: DswTokens.fontSizeXxs, color: t.textSecondary),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _FormFieldGroup(
                          label: '地址',
                          child: TextFormField(
                            key: const Key('host-field-address'),
                            controller: _address,
                            decoration: const InputDecoration(
                              // F7 文案：提示只留「域名或 IP」。
                              hintText: kHostAddressHint,
                              helperText: '只填主机名或 IP；有挂载路径可写成 nas.local/dsh',
                            ),
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                            validator: (_) => validate(
                              name: _name.text,
                              address: _address.text,
                              port: _port.text,
                              token: _token.text,
                              accessLink: _accessLink.text,
                            ).addressError,
                          ),
                        ),
                        _FormFieldGroup(
                          label: '端口',
                          child: TextFormField(
                            key: const Key('host-field-port'),
                            controller: _port,
                            decoration: const InputDecoration(
                              hintText: '3080',
                              helperText: '留空则用协议默认端口（http 80 / https 443）',
                            ),
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                            validator: (_) => validate(
                              name: _name.text,
                              address: _address.text,
                              port: _port.text,
                              token: _token.text,
                              accessLink: _accessLink.text,
                            ).portError,
                          ),
                        ),
                        _FormFieldGroup(
                          label: '令牌（选填）',
                          // 有自签名开关时它是最后一个字段组，卡底留白交给
                          // 开关行自己的 vertical padding（12）。
                          last: !_isHttps,
                          child: TextFormField(
                            key: const Key('host-field-token'),
                            controller: _token,
                            obscureText: _obscureToken,
                            decoration: InputDecoration(
                              hintText: hasStoredToken
                                  ? '留空表示不修改已保存的令牌'
                                  : '访问链接里的 access_token，或 dsh web 的 launch token',
                              suffixIcon: TextButton(
                                onPressed: () => setState(() => _obscureToken = !_obscureToken),
                                child: Text(
                                  _obscureToken ? '显示' : '隐藏',
                                  style: TextStyle(fontSize: DswTokens.fontSizeXxs, color: t.textSecondary),
                                ),
                              ),
                            ),
                            validator: (_) => validate(
                              name: _name.text,
                              address: _address.text,
                              port: _port.text,
                              token: _token.text,
                              accessLink: _accessLink.text,
                            ).tokenError,
                          ),
                        ),
                        // 「允许自签名证书」：仅 https 出现，作为字段卡的最后一组。
                        if (_isHttps)
                          _FormSwitchRow(
                            title: '允许自签名证书',
                            description: '仅 HTTPS 生效：跳过证书校验，适合自建反代的 NAS',
                            value: _allowSelfSigned,
                            onChanged: (v) => setState(() => _allowSelfSigned = v),
                          ),
                      ],
                    ),
                    // ── 「设为默认主机」单独一张卡（0.1.10 D4）──────────────
                    //
                    // 用户明确「除了设为默认主机外，其他都在一个卡片内」，
                    // 所以这一项保持独立卡片、也保持原来的开关行样式。
                    Padding(
                      padding: const EdgeInsets.only(top: SettingsHomeMetrics.sectionGapWithTitle),
                      child: SettingsGroupCard(
                        dividerInset: HostPageMetrics.currentPaddingX,
                        children: [
                          _FormSwitchRow(
                            title: '设为默认主机',
                            description: '启动时自动连接这台主机',
                            value: _makeDefault,
                            onChanged: (v) => setState(() => _makeDefault = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: HostPageMetrics.pagePaddingBottom),
                    // 底部按钮：取消（次）+ 保存（主，黑底白字），与账号页按钮同规格。
                    Row(
                      children: [
                        Expanded(
                          child: _FormButton(
                            key: const ValueKey<String>('host-form-cancel'),
                            label: '取消',
                            primary: false,
                            onTap: _saving ? null : () => Navigator.of(context).maybePop(),
                          ),
                        ),
                        const SizedBox(width: SettingsHomeMetrics.buttonGap),
                        Expanded(
                          child: _FormButton(
                            key: const ValueKey<String>('host-form-save'),
                            label: '保存',
                            primary: true,
                            busy: _saving,
                            onTap: _saving ? null : _submit,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 字段卡里的**一组**：卡内小标题（13/400 次要色）+ 字段本体。
///
/// 0.1.10（D4）：五字段合并进同一张卡片后，本组件不再自己包
/// [SettingsGroupCard]，只出「标题 + 内容」两段，由外层那张卡统一收。
///
/// 几何约定：
/// - 组与组之间用卡内留白 [kFormFieldGroupGap]（20）分隔，**不画分隔线**
///   （F6：只有账号卡有行间分隔线）；
/// - 第一组顶部不留白（[first]，卡片自己的内边距已经给了 16）；
/// - 最后一组底部不留白（[last]）—— 若其后还有「允许自签名证书」开关行，
///   则由开关行自己的 `vertical: 12` 提供底部呼吸；
/// - 小标题与输入框之间仍是 [SettingsHomeMetrics.sectionLabelGap]（8），
///   与一级页段标题→卡片间距同源。
class _FormFieldGroup extends StatelessWidget {
  const _FormFieldGroup({
    required this.label,
    required this.child,
    this.first = false,
    this.last = false,
  });

  /// 卡内分组小标题（名称 / 地址 / 端口 / 令牌 / 访问链接）。
  final String label;

  /// 字段本体（输入框）。
  final Widget child;

  /// 是不是卡内第一组（顶部不留白）。
  final bool first;

  /// 是不是卡内最后一组（底部不留白）。
  final bool last;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: HostPageMetrics.currentPaddingX,
        right: HostPageMetrics.currentPaddingX,
        top: first ? DswTokens.space16 : kFormFieldGroupGap,
        bottom: last ? DswTokens.space16 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 卡内分组小标题（13/400 次要色，与一级页段标题同规格）。
          Padding(
            padding: const EdgeInsets.only(
              left: DswTokens.space4,
              bottom: SettingsHomeMetrics.sectionLabelGap,
            ),
            child: Text(
              label,
              key: ValueKey<String>('host-field-label-$label'),
              style: TextStyle(
                fontSize: DswTokens.fontSizeXs,
                fontWeight: DswTokens.weightRegular,
                color: colors.textSecondary,
                height: 1,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// 字段卡内相邻两组的留白（0.1.10 D4：用留白分隔，不用分隔线）。
const double kFormFieldGroupGap = DswTokens.space20;

/// 表单页头：左返回 44×44 + 居中标题 17/600（高度 60，与远程主机页一致）。
class _FormHeader extends StatelessWidget {
  const _FormHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SizedBox(
      height: HostPageMetrics.topBarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: HostPageMetrics.pagePaddingX),
        child: Row(
          children: [
            SizedBox(
              width: SettingsHomeMetrics.topBarHeight,
              height: SettingsHomeMetrics.topBarHeight,
              child: InkWell(
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                onTap: () => Navigator.of(context).maybePop(),
                child: Semantics(
                  button: true,
                  label: '返回',
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
                  ),
                ),
              ),
            ),
            Expanded(child: SettingsSmallTitle(title: title)),
            const SizedBox(width: SettingsHomeMetrics.topBarHeight),
          ],
        ),
      ),
    );
  }
}

/// 表单里的开关行：左标题 16 + 说明 13 灰 + 右侧 [HostSwitch]。
class _FormSwitchRow extends StatelessWidget {
  const _FormSwitchRow({
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HostPageMetrics.currentPaddingX,
        vertical: DswTokens.space12,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeM,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: DswTokens.space2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeXs,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: HostPageMetrics.rowGap),
          HostSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 表单底部按钮：主按钮黑底白字 / 次按钮白底描边黑字，高 46、圆角 10。
class _FormButton extends StatelessWidget {
  const _FormButton({
    super.key,
    required this.label,
    required this.primary,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final bool primary;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Color fill = primary
        ? (dark ? colors.textPrimary : const Color(0xFF111214))
        : colors.cardFill;
    final Color textColor = primary ? (dark ? colors.cardFill : Colors.white) : colors.textPrimary;
    return SizedBox(
      height: SettingsHomeMetrics.buttonHeight,
      child: Material(
        color: onTap == null ? fill.withValues(alpha: 0.5) : fill,
        borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed)
                ? (primary ? Colors.white.withValues(alpha: 0.08) : colors.pressed)
                : Colors.transparent,
          ),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
              border: primary
                  ? null
                  : Border.all(
                      color: colors.sheetButtonBorder,
                      width: SettingsHomeMetrics.cardBorderWidth,
                    ),
            ),
            child: busy
                ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: DshSheetMetrics.buttonFontSize,
                      fontWeight: DswTokens.weightSemiBold,
                      color: textColor,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
