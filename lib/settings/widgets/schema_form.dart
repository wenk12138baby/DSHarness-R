/// schema 驱动的动态设置表单（核心）。
///
/// 依据（只读源码）：
/// - `packages/dsh_client/lib/src/engine_settings_api.dart` 的 [SchemaNode] /
///   [SchemaMeta]：`type` 取自 schemastery 的 `Schema.extend`（`object` / `dict` /
///   `array` / `tuple` / `union` / `intersect` / `const` / `string` / `number` /
///   `boolean` / `bitset` / `function` / `is` / `any` / `never` / `transform` / `lazy`）；
///   枚举不是独立 type，而是 `union` 的成员全是 `const`（[SchemaNode.enumValues]）；
///   meta 里**没有** `label` 字段，中文标签在 `meta.title`（[LocalizedText]），
///   说明在 `meta.description`。
/// - 规格 §4.3：写回语义是「parse → set → settings.update」，校验失败不落盘。
///
/// 覆盖范围（用户 2026-11-27 决策）：基本类型 + 一层嵌套；数组支持标量列表，
/// 对象数组首版只读。
library;

import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart' show SchemaMeta, SchemaNode, jsonEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_exceptions.dart';
import '../../api/api_providers.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import 'dsh_bottom_sheet.dart' show showDshNoticeSheet;
import 'settings_ui.dart';

/// namespace 的结构化表单。
///
/// 顶层 [node] 通常是 `object`：每个字段一行；字段自身还是 `object` 时
/// 渲染成「进入编辑」的二级页（只展开这一层，符合「一层嵌套」的决策）。
class SchemaForm extends ConsumerStatefulWidget {
  const SchemaForm({
    super.key,
    required this.ns,
    required this.node,
    required this.value,
    this.onChanged,
    this.revision,
    this.showSaveButton = true,
    this.scrollable = true,
    this.hiddenFields = const <String>{},
  });

  final String ns;
  final SchemaNode node;
  final Map<String, Object?> value;

  /// 草稿变化 / 点保存时回吐「相对 [value] 的 patch」。
  final void Function(Map<String, Object?> patch)? onChanged;

  /// 提交用的 revision；为空时只回吐 patch、不发 RPC（供嵌入方自行保存）。
  final int? revision;

  final bool showSaveButton;
  final bool scrollable;

  /// 不渲染的字段（例如原生端已有等价控件、不想让用户看到重复开关）。
  final Set<String> hiddenFields;

  @override
  ConsumerState<SchemaForm> createState() => _SchemaFormState();
}

class _SchemaFormState extends ConsumerState<SchemaForm> {
  late Map<String, Object?> _draft = {...widget.value};
  bool _saving = false;

  @override
  void didUpdateWidget(SchemaForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部值换了（例如保存后 invalidate 重新 describe）才重置草稿。
    if (!identical(oldWidget.value, widget.value) && !jsonEquals(oldWidget.value, widget.value)) {
      _draft = {...widget.value};
    }
  }

  /// 相对 [SchemaForm.value] 的差异；空表示没改。
  Map<String, Object?> get _patch {
    final patch = <String, Object?>{};
    for (final entry in _draft.entries) {
      if (!widget.value.containsKey(entry.key) || !jsonEquals(widget.value[entry.key], entry.value)) {
        patch[entry.key] = entry.value;
      }
    }
    return patch;
  }

  void _handleDraft(Map<String, Object?> next) {
    setState(() => _draft = next);
    widget.onChanged?.call(_patch);
  }

  Future<void> _save() async {
    final patch = _patch;
    if (patch.isEmpty) {
      _toast('没有需要保存的改动');
      return;
    }
    final revision = widget.revision;
    if (revision == null) {
      widget.onChanged?.call(patch);
      _toast('已收集改动（未配置 revision，未提交）');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(settingsRepositoryProvider)
          .updateNamespace(widget.ns, patch, expectedRevision: revision.toString());
      if (!mounted) return;
      // 两种数据源都要刷新：分区页读 family，通用设置页读整个 describe。
      ref.invalidate(settingsNamespaceProvider(widget.ns));
      ref.invalidate(settingsDescriptionProvider);
      _toast('已保存');
    } on ApiConflictException {
      if (!mounted) return;
      _toast('设置已被远端修改，请刷新后重试');
    } on ApiException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// F5：提示统一走底部弹层（单按钮「确认」）。
  void _toast(String text) {
    unawaited(showDshNoticeSheet(context, title: text));
  }

  @override
  Widget build(BuildContext context) {
    final fields = _SchemaFieldsEditor(
      node: widget.node,
      initial: _draft,
      hidden: widget.hiddenFields,
      onDraft: _handleDraft,
    );
    if (!widget.showSaveButton) {
      return widget.scrollable ? ListView(padding: kSettingsBodyPadding, children: [fields]) : fields;
    }
    final t = context.dsw;
    final actions = Padding(
      padding: const EdgeInsets.only(top: DswTokens.space8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          SizedBox(
            height: 40,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(backgroundColor: t.buttonPrimaryFill),
              child: _saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ),
        ],
      ),
    );
    if (!widget.scrollable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [fields, actions],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: ListView(padding: kSettingsBodyPadding, children: [fields])),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            DswTokens.pagePadding,
            0,
            DswTokens.pagePadding,
            DswTokens.space12,
          ),
          child: actions,
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 字段编辑区
// -----------------------------------------------------------------------------

/// 按 [node] 渲染一层字段。每次改动回吐完整的 map（含未改字段）。
class _SchemaFieldsEditor extends StatefulWidget {
  const _SchemaFieldsEditor({
    required this.node,
    required this.initial,
    required this.onDraft,
    this.hidden = const <String>{},
  });

  final SchemaNode node;
  final Map<String, Object?> initial;
  final Set<String> hidden;
  final ValueChanged<Map<String, Object?>> onDraft;

  @override
  State<_SchemaFieldsEditor> createState() => _SchemaFieldsEditorState();
}

class _SchemaFieldsEditorState extends State<_SchemaFieldsEditor> {
  late Map<String, Object?> _values = {...widget.initial};

  void _set(String key, Object? value) {
    setState(() {
      if (value == _unset) {
        _values = {..._values}..remove(key);
      } else {
        _values = {..._values, key: value};
      }
    });
    widget.onDraft(_values);
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.node.fields;
    if (fields == null || fields.isEmpty) {
      return SettingsEmptyState(
        message: widget.node.type == 'object' ? '这个设置没有可编辑的字段' : '暂不支持该 schema 类型：${widget.node.type}',
      );
    }
    final rows = <Widget>[];
    for (final entry in fields.entries) {
      final node = entry.value;
      final meta = node.effective.meta;
      if (meta.hidden || widget.hidden.contains(entry.key)) continue;
      rows.add(
        _SchemaFieldRow(
          key: ValueKey('field:${entry.key}'),
          fieldKey: entry.key,
          node: node,
          value: _values[entry.key],
          onChanged: (value) => _set(entry.key, value),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

/// 单字段。
class _SchemaFieldRow extends StatelessWidget {
  const _SchemaFieldRow({
    super.key,
    required this.fieldKey,
    required this.node,
    required this.value,
    required this.onChanged,
  });

  final String fieldKey;
  final SchemaNode node;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final effective = node.effective;
    final meta = effective.meta;
    final label = _labelOf(fieldKey, meta);
    final description = meta.description?.resolve('zh');
    final disabled = meta.disabled;

    // 枚举：`union` 的成员全是 `const`。
    final enumValues = effective.enumValues;
    if (enumValues != null && enumValues.isNotEmpty) {
      return _EnumField(
        label: label,
        description: description,
        values: enumValues,
        value: value,
        enabled: !disabled,
        onChanged: onChanged,
      );
    }

    switch (effective.type) {
      case 'boolean':
        return SettingsRow(
          title: label,
          description: description,
          trailing: Switch(
            value: value == true,
            onChanged: disabled ? null : onChanged,
          ),
        );
      case 'string':
        return _TextField(
          label: label,
          description: description,
          value: value,
          secret: effective.isSecret,
          enabled: !disabled,
          onChanged: onChanged,
        );
      case 'number':
      case 'integer':
        return _TextField(
          label: label,
          description: description,
          value: value,
          numeric: true,
          enabled: !disabled,
          hint: _numberHint(meta),
          onChanged: onChanged,
        );
      case 'array':
      case 'tuple':
        return _ArrayField(
          label: label,
          description: description,
          node: effective,
          value: value,
          enabled: !disabled,
          onChanged: onChanged,
        );
      case 'object':
      case 'intersect':
        return _NestedObjectField(
          label: label,
          description: description,
          node: effective,
          value: value,
          onChanged: onChanged,
        );
      case 'const':
        return SettingsRow(
          title: label,
          description: description,
          trailing: Text(
            '${effective.value}',
            style: TextStyle(fontSize: DswTokens.fontSizeXs, color: context.dsw.textSecondary),
          ),
        );
      default:
        return _ReadonlyField(label: label, description: description, node: effective, value: value);
    }
  }
}

/// 字段中文名：`meta.title` 优先（schemastery 的 `.title()` / `.description()`），
/// 没有就退回字段 key。
String _labelOf(String key, SchemaMeta meta) => meta.title?.resolve('zh') ?? key;

String? _numberHint(SchemaMeta meta) {
  final parts = <String>[];
  if (meta.min != null) parts.add('最小 ${_trim(meta.min!)}');
  if (meta.max != null) parts.add('最大 ${_trim(meta.max!)}');
  if (meta.step != null) parts.add('步进 ${_trim(meta.step!)}');
  return parts.isEmpty ? null : parts.join(' · ');
}

String _trim(num n) => n is int || n == n.roundToDouble() ? n.toInt().toString() : n.toString();

/// 用哨兵表示「移除这个键」。
const Object _unset = _Unset();
class _Unset {
  const _Unset();
}

// -----------------------------------------------------------------------------
// 各类型控件
// -----------------------------------------------------------------------------

class _TextField extends StatefulWidget {
  const _TextField({
    required this.label,
    required this.onChanged,
    this.description,
    this.value,
    this.secret = false,
    this.numeric = false,
    this.enabled = true,
    this.hint,
  });

  final String label;
  final String? description;
  final Object? value;
  final bool secret;
  final bool numeric;
  final bool enabled;
  final String? hint;
  final ValueChanged<Object?> onChanged;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final TextEditingController _controller = TextEditingController(text: _asText(widget.value));
  late final FocusNode _focus = FocusNode();

  static String _asText(Object? value) => value == null ? '' : '$value';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_TextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && _asText(widget.value) != _controller.text) {
      _controller.text = _asText(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (!widget.enabled) return;
    final text = _controller.text.trim();
    if (!widget.numeric) {
      widget.onChanged(text.isEmpty ? null : text);
      return;
    }
    if (text.isEmpty) {
      widget.onChanged(null);
      return;
    }
    final parsed = num.tryParse(text);
    widget.onChanged(parsed ?? text);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return SettingsRow(
      title: widget.label,
      description: widget.description,
      trailing: SizedBox(
        width: 160,
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          enabled: widget.enabled,
          obscureText: widget.secret,
          keyboardType: widget.numeric ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textPrimary),
          decoration: InputDecoration(
            hintText: widget.secret ? '已设置（留空表示不修改）' : widget.hint,
            isDense: true,
          ),
          onSubmitted: (_) => _commit(),
          // 每次输入就回吐草稿：设置页的「保存」只提交 diff，草稿先留在本地。
          onChanged: (_) => _commit(),
        ),
      ),
    );
  }
}

class _EnumField extends StatelessWidget {
  const _EnumField({
    required this.label,
    required this.values,
    required this.value,
    required this.onChanged,
    this.description,
    this.enabled = true,
  });

  final String label;
  final String? description;
  final List<Object?> values;
  final Object? value;
  final bool enabled;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final current = values.any((v) => jsonEquals(v, value)) ? value : values.first;
    return SettingsRow(
      title: label,
      description: description,
      trailing: SizedBox(
        width: 160,
        child: DropdownButtonFormField<Object?>(
          initialValue: current,
          isDense: true,
          isExpanded: true,
          style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textPrimary),
          items: [
            for (final v in values)
              DropdownMenuItem<Object?>(value: v, child: Text('$v', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: enabled ? onChanged : null,
        ),
      ),
    );
  }
}

/// 标量数组：可增删的输入行；对象数组首版只读。
class _ArrayField extends StatefulWidget {
  const _ArrayField({
    required this.label,
    required this.node,
    required this.value,
    required this.onChanged,
    this.description,
    this.enabled = true,
  });

  final String label;
  final String? description;
  final SchemaNode node;
  final Object? value;
  final bool enabled;
  final ValueChanged<Object?> onChanged;

  @override
  State<_ArrayField> createState() => _ArrayFieldState();
}

class _ArrayFieldState extends State<_ArrayField> {
  late List<Object?> _items = _read(widget.value);
  final List<TextEditingController> _controllers = [];

  static List<Object?> _read(Object? value) => value is List ? List<Object?>.of(value) : <Object?>[];

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  @override
  void didUpdateWidget(_ArrayField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!jsonEquals(oldWidget.value, widget.value) && jsonEquals(widget.value, _items) == false) {
      _items = _read(widget.value);
      _disposeControllers();
      _syncControllers();
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final c in _controllers) {
      c.dispose();
    }
    _controllers.clear();
  }

  void _syncControllers() {
    for (final item in _items) {
      _controllers.add(TextEditingController(text: item == null ? '' : '$item'));
    }
  }

  bool get _scalar {
    final inner = widget.node.inner?.effective;
    if (inner == null) return true;
    return inner.enumValues != null ||
        inner.type == 'string' ||
        inner.type == 'number' ||
        inner.type == 'integer' ||
        inner.type == 'boolean';
  }

  void _emit() => widget.onChanged(List<Object?>.of(_items));

  void _add() {
    setState(() {
      _items = [..._items, null];
      _controllers.add(TextEditingController());
    });
    _emit();
  }

  void _remove(int index) {
    setState(() {
      _items = [..._items]..removeAt(index);
      _controllers.removeAt(index).dispose();
    });
    _emit();
  }

  void _update(int index, String text) {
    final inner = widget.node.inner?.effective;
    Object? parsed;
    if (text.trim().isEmpty) {
      parsed = null;
    } else if (inner != null && (inner.type == 'number' || inner.type == 'integer')) {
      parsed = num.tryParse(text.trim()) ?? text.trim();
    } else if (inner != null && inner.type == 'boolean') {
      parsed = text.trim() == 'true';
    } else {
      parsed = text.trim();
    }
    _items = [..._items];
    _items[index] = parsed;
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    if (!_scalar) {
      return SettingsRow(
        title: widget.label,
        description: widget.description,
        showDivider: false,
        trailing: Text(
          '${_items.length} 项，首版暂不支持编辑',
          style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DswTokens.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.label,
            style: TextStyle(
              fontSize: DswTokens.fontSizeS,
              fontWeight: DswTokens.weightMedium,
              color: t.textPrimary,
            ),
          ),
          if (widget.description != null)
            Padding(
              padding: const EdgeInsets.only(top: DswTokens.space2),
              child: Text(
                widget.description!,
                style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary),
              ),
            ),
          const SizedBox(height: DswTokens.space8),
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: DswTokens.space8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: ValueKey('array:$i'),
                      controller: _controllers[i],
                      enabled: widget.enabled,
                      style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textPrimary),
                      decoration: const InputDecoration(isDense: true, hintText: '值'),
                      onChanged: (text) => _update(i, text),
                    ),
                  ),
                  const SizedBox(width: DswTokens.space4),
                  IconButton(
                    tooltip: '删除',
                    onPressed: widget.enabled ? () => _remove(i) : null,
                    icon: DswIcon(DswIcons.delete, size: 16, color: t.textTertiary),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.enabled ? _add : null,
              icon: DswIcon(DswIcons.plus, size: 14, color: t.textPrimary),
              label: const Text('添加一项'),
            ),
          ),
          Divider(height: DswTokens.strokeWidth, color: t.borderL1),
        ],
      ),
    );
  }
}

/// 嵌套 object：点进二级页编辑（只展开这一层）。
class _NestedObjectField extends StatelessWidget {
  const _NestedObjectField({
    required this.label,
    required this.node,
    required this.value,
    required this.onChanged,
    this.description,
  });

  final String label;
  final String? description;
  final SchemaNode node;
  final Object? value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = value is Map ? (value as Map).cast<String, Object?>() : <String, Object?>{};
    final count = node.fields?.length ?? 0;
    return SettingsNavRow(
      label: label,
      subtitle: description ?? '$count 个字段',
      icon: DswIcon(DswIcons.settings, size: 18, color: context.dsw.textMenuIcon),
      onTap: () async {
        final result = await Navigator.of(context).push<Map<String, Object?>>(
          MaterialPageRoute(
            builder: (_) => _NestedObjectPage(title: label, node: node, value: current),
          ),
        );
        if (result != null) onChanged(result);
      },
    );
  }
}

class _NestedObjectPage extends StatefulWidget {
  const _NestedObjectPage({required this.title, required this.node, required this.value});

  final String title;
  final SchemaNode node;
  final Map<String, Object?> value;

  @override
  State<_NestedObjectPage> createState() => _NestedObjectPageState();
}

class _NestedObjectPageState extends State<_NestedObjectPage> {
  late Map<String, Object?> _draft = {...widget.value};

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return SettingsScaffold(
      title: widget.title,
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: kSettingsBodyPadding,
              children: [
                _SchemaFieldsEditor(
                  node: widget.node,
                  initial: _draft,
                  onDraft: (next) => _draft = next,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DswTokens.pagePadding,
              DswTokens.space8,
              DswTokens.pagePadding,
              DswTokens.space12,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
                const SizedBox(width: DswTokens.space8),
                SizedBox(
                  height: 40,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_draft),
                    style: FilledButton.styleFrom(backgroundColor: t.buttonPrimaryFill),
                    child: const Text('完成'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 认不出的类型：只读 JSON 片段。
class _ReadonlyField extends StatelessWidget {
  const _ReadonlyField({
    required this.label,
    required this.node,
    required this.value,
    this.description,
  });

  final String label;
  final String? description;
  final SchemaNode node;
  final Object? value;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final text = value == null ? '—' : _pretty(value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DswTokens.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: DswTokens.fontSizeS, color: t.textPrimary)),
          if (description != null)
            Padding(
              padding: const EdgeInsets.only(top: DswTokens.space2),
              child: Text(
                description!,
                style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary),
              ),
            ),
          const SizedBox(height: DswTokens.space4),
          SettingsCodeBlock(text: '$text\n（只读：${node.type}）'),
          Divider(height: DswTokens.strokeWidth, color: t.borderL1),
        ],
      ),
    );
  }

  static String _pretty(Object? value) {
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } on Object {
      return '$value';
    }
  }
}
