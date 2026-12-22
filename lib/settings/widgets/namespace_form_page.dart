/// 一个 settings namespace 的独立表单页（schema 驱动）。
///
/// 供「模型」「内置插件」「Agent 预设」「第三方插件」以及「主机区」的各个
/// `plugins.item` 页复用：所有分区都只是「读 describe → 渲染 schema → 写 update」。
library;

import 'package:dsh_client/dsh_client.dart' show SettingsNamespaceView;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_exceptions.dart';
import '../../api/api_providers.dart';
import '../widgets/schema_form.dart';
import '../widgets/settings_ui.dart';

class NamespaceFormPage extends ConsumerWidget {
  const NamespaceFormPage({
    super.key,
    required this.ns,
    required this.title,
    this.subtitle,
    this.showBack = true,
  });

  /// Host 侧命名空间（Loader entry id）。
  final String ns;
  final String title;
  final String? subtitle;
  final bool showBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(settingsNamespaceProvider(ns));
    return SettingsScaffold(
      title: title,
      subtitle: subtitle ?? ns,
      showBack: showBack,
      body: view.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => ListView(
          padding: kSettingsBodyPadding,
          children: [
            SettingsEmptyState(
              message: error is ApiRemoteException && error.code == SettingsErrors.unknownNamespace
                  ? '当前主机没有这个设置项（$ns 未启用）'
                  : '读取设置失败：$error',
            ),
          ],
        ),
        data: (data) => NamespaceFormView(ns: ns, view: data),
      ),
    );
  }
}

/// 直接拿一个已经读到的 [SettingsNamespaceView] 渲染（页面/嵌入两用）。
class NamespaceFormView extends StatelessWidget {
  const NamespaceFormView({super.key, required this.ns, required this.view});

  final String ns;
  final SettingsNamespaceView view;

  @override
  Widget build(BuildContext context) {
    if (!view.writable) {
      return ListView(
        padding: kSettingsBodyPadding,
        children: const [
          SettingsEmptyState(message: '当前 Host 处于只读模式，设置无法修改'),
        ],
      );
    }
    return SchemaForm(
      ns: ns,
      node: view.schema,
      value: view.value,
      revision: view.revision,
    );
  }
}
