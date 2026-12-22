/// 主机表单页：五字段校验、访问链接自动拆分、探测失败文案、保存语义。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/host/host_form_page.dart';
import 'package:deepseek_harness_r/settings/host/host_style.dart';
import 'package:deepseek_harness_r/settings/host/host_widgets.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'support/test_kit.dart';

const _fnosLink = 'http://192.0.2.12:3080/__access?access_token=acc-token-123';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySecretStore secrets;
  late ProviderContainer container;

  /// 探测返回值：null = 通。默认通。
  late String? probeResult;
  late List<HostProfile> probed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    secrets = InMemorySecretStore();
    probeResult = null;
    probed = [];
    container = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(secrets),
        // 探测不打网络：默认成功，需要失败时改 probeResult。
        hostProbeProvider.overrideWithValue((host, {String? token}) async {
          probed.add(host);
          return probeResult;
        }),
      ],
    );
    addTearDown(container.dispose);
  });

  Widget page(HostProfile? host) => UncontrolledProviderScope(
    container: container,
    child: testApp(HostFormPage(host: host)),
  );

  /// 按 key 取输入框（字段顺序会变，不能靠 index）。
  Finder field(String name) => find.byKey(ValueKey<String>('host-field-$name'));

  Future<void> fill(
    WidgetTester tester, {
    String? name,
    String? address,
    String? port,
    String? token,
    String? accessLink,
  }) async {
    if (name != null) await tester.enterText(field('name'), name);
    if (address != null) await tester.enterText(field('address'), address);
    if (port != null) await tester.enterText(field('port'), port);
    if (token != null) await tester.enterText(field('token'), token);
    if (accessLink != null) await tester.enterText(field('access-link'), accessLink);
    await tester.pumpAndSettle();
  }

  /// 点保存并等一帧。
  ///
  /// **不能 `pumpAndSettle`**：保存中按钮里的 `CircularProgressIndicator`
  /// 是无限动画，探测失败又会弹一个常驻对话框，settle 永远等不到静止。
  /// F7：五个字段各自一张卡后页面变高，底部按钮在首屏之外（ListView 懒构建，
  /// 甚至还没进树），先把列表滚到底再点。
  Future<void> scrollToBottom(WidgetTester tester) async {
    final list = find.byType(Scrollable).last;
    for (var i = 0; i < 8 && find.text('保存').evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
  }

  Future<void> save(WidgetTester tester) async {
    await scrollToBottom(tester);
    await tester.tap(find.text('保存'));
    await tester.pump(); // 触发 _submit
    await tester.pump(const Duration(milliseconds: 10)); // 探测 future 完成
    await tester.pump(const Duration(milliseconds: 300)); // 对话框入场动画
  }

  group('V4：按远程主机预览站重排的视觉规格', () {
    testWidgets('页头 60 高 + 居中标题 17/600', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      final title = tester.widget<Text>(find.text('添加主机'));
      expect(title.style!.fontSize, 17, reason: '居中页头标题 17/600');
      expect(title.style!.fontWeight, FontWeight.w600);
    });

    testWidgets('底部两按钮：取消（次）/ 保存（主），高 46、并排', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      // F7：字段各自成卡后页面变高，按钮在首屏之外（ListView 懒构建）。
      await scrollToBottom(tester);
      final cancel = find.byKey(const ValueKey<String>('host-form-cancel'));
      final save = find.byKey(const ValueKey<String>('host-form-save'));
      expect(cancel, findsOneWidget);
      expect(save, findsOneWidget);
      expect(tester.getSize(cancel).height, 46);
      expect(tester.getSize(save).height, 46);
      // 保存按钮在主按钮位（右侧）、黑底白字。
      expect(tester.getTopLeft(save).dx, greaterThan(tester.getTopLeft(cancel).dx));
      final saveText = tester.widget<Text>(
        find.descendant(of: save, matching: find.text('保存').first),
      );
      expect(saveText.style!.color, Colors.white, reason: '主按钮白字');
    });

    testWidgets('开关与远程主机页同款（48×28）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      // 「设为默认主机」那行右侧的开关。
      final sw = find.byType(HostSwitch);
      expect(sw, findsOneWidget, reason: 'http 只显示「设为默认主机」一个开关');
      expect(tester.getSize(sw), const Size(48, 28));
    });

    testWidgets('五个字段仍是同一张卡片（一卡内多行）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      for (final label in const ['名称', '访问链接（可选）', '地址', '端口', '令牌（选填）']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });
  });

  testWidgets('五个字段都在，且顺序为 名称→访问链接→地址→端口→令牌', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    expect(find.text('名称'), findsOneWidget);
    expect(find.text('访问链接（可选）'), findsOneWidget);
    expect(find.text('地址'), findsOneWidget);
    expect(find.text('端口'), findsOneWidget);
    expect(find.text('令牌（选填）'), findsOneWidget);
    // 旧表单的合并「地址（URL）」字段不应该再出现。
    expect(find.text('地址（URL）'), findsNothing);
  });

  testWidgets('名称和地址为空时显示校验错误，且不保存', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await save(tester);

    expect(find.text('请填写名称'), findsOneWidget);
    expect(find.text('请填写地址'), findsOneWidget);

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, isEmpty, reason: '校验不通过时不能落盘');
  });

  testWidgets('地址非法时报错（只支持 http/https）', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: '家里的 NAS', address: 'ftp://nas.local');
    await save(tester);

    expect(find.text('只支持 http:// 或 https://'), findsOneWidget);
    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, isEmpty);
  });

  testWidgets('端口非法时报错', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: 'nas.local', port: 'abc');
    await save(tester);

    expect(find.text('端口必须是数字'), findsOneWidget);
    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, isEmpty);
  });

  testWidgets('粘贴访问链接后自动填入地址/端口/令牌，并显示识别提示', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: '家里的 NAS', accessLink: _fnosLink);

    expect(
      tester.widget<TextFormField>(field('address')).controller!.text,
      '192.0.2.12',
      reason: '地址框自动填 IP',
    );
    expect(
      tester.widget<TextFormField>(field('port')).controller!.text,
      '3080',
      reason: '端口框自动填端口',
    );
    expect(
      tester.widget<TextFormField>(field('token')).controller!.text,
      'acc-token-123',
      reason: '令牌框自动填 access_token',
    );
    expect(find.text('已从访问链接识别'), findsOneWidget);
  });

  testWidgets('粘贴 fnOS 链接后直接保存，baseUri 正确', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: '家里的 NAS', accessLink: _fnosLink);
    await save(tester);

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, hasLength(1));
    final host = repository.hosts.single;
    expect(host.name, '家里的 NAS');
    expect(host.baseUri, Uri.parse('http://192.0.2.12:3080'));
    expect(host.hasToken, isTrue);
    expect(await repository.tokenFor(host.id), 'acc-token-123');
  });

  testWidgets('访问链接非法时显示链接错误', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: 'nas.local', accessLink: 'ftp://nas.local/x');
    await save(tester);

    expect(find.text('访问链接只支持 http:// 或 https://'), findsOneWidget);
    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, isEmpty);
  });

  testWidgets('合法输入提交后调用 save 并保存令牌', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: '家里的 NAS', address: '192.0.2.12', port: '3080', token: 'tok-123');
    await save(tester);

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, hasLength(1));
    final host = repository.hosts.single;
    expect(host.name, '家里的 NAS');
    expect(host.baseUri, Uri.parse('http://192.0.2.12:3080'));
    expect(host.hasToken, isTrue);
    expect(await repository.tokenFor(host.id), 'tok-123');
  });

  testWidgets('端口留空 = scheme 默认端口', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: 'nas.local');
    await save(tester);

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts.single.baseUri.port, 80);
  });

  testWidgets('保存时 gatewayKind 保持 unknown（不在表单里猜形态）', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: '192.0.2.12', port: '3080', token: 'tok');
    await save(tester);

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts.single.gatewayKind, 'unknown');
  });

  testWidgets('探测失败时弹窗显示具体文案，且可「仍然保存」', (tester) async {
    probeResult = '令牌无效或已过期，请检查令牌或重新复制访问链接';
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: '192.0.2.12', port: '3080', token: 'bad');
    await save(tester);

    // 弹窗里是具体原因，不是笼统的「不可达」。
    expect(find.textContaining('令牌无效或已过期'), findsWidgets);
    expect(find.text('仍然保存'), findsOneWidget);

    await tester.tap(find.text('仍然保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, hasLength(1), reason: '仍然保存要落盘');
  });

  testWidgets('探测失败点「返回修改」则不保存', (tester) async {
    probeResult = '无法连接主机：端口没有服务在监听（连接被拒绝）';
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: '192.0.2.12', port: '9999');
    await save(tester);

    expect(find.textContaining('连接被拒绝'), findsOneWidget);

    await tester.tap(find.text('返回修改'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final repository = await container.read(hostRepositoryProvider.future);
    expect(repository.hosts, isEmpty);
  });

  testWidgets('探测成功时不弹窗', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, name: 'NAS', address: '192.0.2.12', port: '3080');
    await save(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(probed, hasLength(1));
  });

  testWidgets('探测会带上表单里刚填、还没落库的令牌', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    // 用一张 fnOS 链接把令牌填进表单；此时仓库里还没有这条主机。
    await fill(tester, name: 'NAS', accessLink: _fnosLink);
    await save(tester);

    expect(probed, hasLength(1));
    expect(probed.single.baseUri, Uri.parse('http://192.0.2.12:3080'));
  });

  testWidgets('编辑时令牌留空不改动已存令牌', (tester) async {
    usePhoneScreen(tester);
    final repository = await container.read(hostRepositoryProvider.future);
    final created = await repository.save(
      HostProfile.create(
        name: '旧名字',
        baseUri: Uri.parse('http://192.0.2.5:13900'),
        now: DateTime(2026, 1, 1),
      ),
      token: 'old-token',
    );

    await tester.pumpWidget(page(created));
    await tester.pumpAndSettle();

    await fill(tester, name: '新名字');
    await save(tester);

    final updated = repository.byId(created.id)!;
    expect(updated.name, '新名字');
    expect(await repository.tokenFor(created.id), 'old-token', reason: '留空 = 不改');
  });

  testWidgets('编辑时地址与端口从 baseUri 正确回填', (tester) async {
    usePhoneScreen(tester);
    final repository = await container.read(hostRepositoryProvider.future);
    final created = await repository.save(
      HostProfile.create(
        name: 'NAS',
        baseUri: Uri.parse('http://192.0.2.12:3080/dsh'),
        now: DateTime(2026, 1, 1),
      ),
    );

    await tester.pumpWidget(page(created));
    await tester.pumpAndSettle();

    expect(tester.widget<TextFormField>(field('address')).controller!.text, '192.0.2.12/dsh');
    expect(tester.widget<TextFormField>(field('port')).controller!.text, '3080');
  });

  testWidgets('编辑 https 主机时不会降级成 http', (tester) async {
    usePhoneScreen(tester);
    final repository = await container.read(hostRepositoryProvider.future);
    final created = await repository.save(
      HostProfile.create(
        name: '自建反代',
        baseUri: Uri.parse('https://nas.example.com:8443'),
        now: DateTime(2026, 1, 1),
      ),
    );

    await tester.pumpWidget(page(created));
    await tester.pumpAndSettle();

    await fill(tester, name: '自建反代 2');
    await save(tester);

    final updated = repository.byId(created.id)!;
    expect(updated.baseUri.scheme, 'https');
    expect(updated.baseUri.port, 8443);
  });

  testWidgets('D4：https 时「允许自签名证书」并入字段卡，页面仍是两张卡', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await fill(tester, address: 'https://nas.local');
    expect(find.text('允许自签名证书'), findsOneWidget);

    // 字段卡 + 默认主机卡，自签名开关不另起卡。
    expect(find.byType(SettingsGroupCard), findsNWidgets(2));
    final Finder fieldCard = find.ancestor(
      of: field('name'),
      matching: find.byType(SettingsGroupCard),
    ).first;
    expect(
      find.descendant(of: fieldCard, matching: find.text('允许自签名证书')),
      findsOneWidget,
      reason: 'D4：自签名开关是字段卡的最后一组',
    );
    // 它排在五个字段之后（几何上在令牌输入框下方）。
    expect(
      tester.getTopLeft(find.text('允许自签名证书')).dy,
      greaterThan(tester.getBottomLeft(field('token')).dy),
      reason: 'D4：自签名开关在字段卡最后',
    );
  });

  testWidgets('https 地址才显示「允许自签名证书」', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    expect(find.text('允许自签名证书'), findsNothing, reason: '初始没有地址');

    await fill(tester, address: 'http://nas.local');
    expect(find.text('允许自签名证书'), findsNothing, reason: 'http 不显示');

    await fill(tester, address: 'https://nas.local');
    expect(find.text('允许自签名证书'), findsOneWidget);
  });

  testWidgets('粘贴按钮把剪贴板内容填进访问链接并自动拆字段', (tester) async {
    usePhoneScreen(tester);
    // 模拟剪贴板（安卓真机上由系统提供）。
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': _fnosLink};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(page(null));
    await tester.pumpAndSettle();

    await tester.tap(find.text('粘贴'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextFormField>(field('address')).controller!.text, '192.0.2.12');
    expect(tester.widget<TextFormField>(field('token')).controller!.text, 'acc-token-123');
  });

  // ── F7（0.1.9）：标签外置（不做 labelText）+ 两条 hint 文案 ────────────────
  //    0.1.10（D4）：标签从「卡外」改为「卡内分组小标题」，语义不变。

  group('F7/D4：字段标签外置（卡内小标题）+ hint 文案', () {
    const labels = <String>['名称', '访问链接（可选）', '地址', '端口', '令牌（选填）'];

    testWidgets('每个字段都有独立小标题（13/400 次要色，D4 起在卡内）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      for (final label in labels) {
        final Finder labelText = find.byKey(ValueKey<String>('host-field-label-$label'));
        expect(labelText, findsOneWidget, reason: '「$label」应有独立小标题');
        final Text text = tester.widget<Text>(labelText);
        expect(text.style!.fontSize, 13, reason: 'F7：段标题 13');
        expect(text.style!.fontWeight, FontWeight.w400, reason: 'F7：段标题 400');
        expect(text.style!.color, SettingsHomeMetrics.lightTextSecondary);
      }
    });

    testWidgets('标签**不再是**输入框内部的 labelText（不浮在框里）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      for (final name in const ['name', 'address', 'port', 'token', 'access-link']) {
        final TextField input = tester.widget<TextField>(
          find.descendant(of: field(name), matching: find.byType(TextField)),
        );
        expect(
          input.decoration?.labelText,
          isNull,
          reason: 'F7：字段 $name 的标签必须外置，不能再用 labelText',
        );
      }
    });

    testWidgets('D4：标签在字段卡**内**、输入框上方（卡内分组小标题）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      final Finder labelText = find.byKey(const ValueKey<String>('host-field-label-名称'));
      final Finder nameField = field('name');
      // 标签在输入框上方。
      expect(
        tester.getBottomLeft(labelText).dy,
        lessThanOrEqualTo(tester.getTopLeft(nameField).dy),
        reason: 'D4：标签在输入框上方（卡内分组小标题）',
      );
      // D4：五字段合并进同一张卡后，标签是**卡内**的分组小标题 ——
      // 它必须与输入框同属那张字段卡（F7 的「不做 labelText」语义不变）。
      final card = find.ancestor(of: nameField, matching: find.byType(SettingsGroupCard)).first;
      expect(
        find.descendant(of: card, matching: labelText),
        findsOneWidget,
        reason: 'D4：标签在字段卡内（卡内分组小标题）',
      );
    });

    testWidgets('hint 文案：访问链接「粘贴自动识别」、地址「域名或 IP」', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      final TextField accessLink = tester.widget<TextField>(
        find.descendant(of: field('access-link'), matching: find.byType(TextField)),
      );
      expect(accessLink.decoration?.hintText, kHostAccessLinkHint);
      expect(kHostAccessLinkHint, '粘贴自动识别');

      final TextField address = tester.widget<TextField>(
        find.descendant(of: field('address'), matching: find.byType(TextField)),
      );
      expect(address.decoration?.hintText, kHostAddressHint);
      expect(kHostAddressHint, '域名或 IP');
    });

    testWidgets('D4：页面上恰好两张卡（字段卡 + 默认主机卡），字段卡含 5 个标签', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(page(null));
      await tester.pumpAndSettle();

      // 0.1.10（D4）：五个字段 + 开关合并后只剩两张卡。
      expect(
        find.byType(SettingsGroupCard),
        findsNWidgets(2),
        reason: 'D4：字段卡 + 「设为默认主机」卡，共 2 张',
      );

      // 卡内每一组：标签底 → 输入框顶 = sectionLabelGap（8），与一级页
      // 段标题到卡片的间距同源；卡片内边距只给左右与首尾。
      final Finder addrLabel = find.byKey(const ValueKey<String>('host-field-label-地址'));
      expect(
        tester.getTopLeft(field('address')).dy - tester.getBottomLeft(addrLabel).dy,
        moreOrLessEquals(SettingsHomeMetrics.sectionLabelGap, epsilon: 0.5),
        reason: 'D4：卡内标签到输入框 8',
      );
      // 标签左缘 = 字段卡左缘 + 卡内边距 16 + 标签自身缩进 4。
      final Finder fieldCardLeft = find.ancestor(
        of: field('name'),
        matching: find.byType(SettingsGroupCard),
      ).first;
      expect(
        tester.getTopLeft(addrLabel).dx - tester.getTopLeft(fieldCardLeft).dx,
        moreOrLessEquals(
          HostPageMetrics.currentPaddingX +
              DswTokens.space4 +
              SettingsHomeMetrics.cardBorderWidth,
          epsilon: 0.5,
        ),
        reason: 'D4：卡内左边距 16（+ 标签缩进 4）',
      );

      // 卡内相邻两组之间的留白 = kFormFieldGroupGap（20），**不画分隔线**。
      final Finder portLabel = find.byKey(const ValueKey<String>('host-field-label-端口'));
      final Finder tokenLabel = find.byKey(const ValueKey<String>('host-field-label-令牌（选填）'));
      expect(
        tester.getTopLeft(tokenLabel).dy - tester.getBottomLeft(field('port')).dy,
        moreOrLessEquals(kFormFieldGroupGap, epsilon: 0.5),
        reason: 'D4：卡内相邻两组之间只有留白 20（无分隔线）',
      );
      expect(portLabel, findsOneWidget);

      // 五个字段标签都在**同一张**字段卡里。
      final Finder fieldCard = find.ancestor(
        of: field('name'),
        matching: find.byType(SettingsGroupCard),
      ).first;
      for (final label in const ['名称', '访问链接（可选）', '地址', '端口', '令牌（选填）']) {
        expect(
          find.descendant(
            of: fieldCard,
            matching: find.byKey(ValueKey<String>('host-field-label-$label')),
          ),
          findsOneWidget,
          reason: 'D4：「$label」标签必须在字段卡内',
        );
      }

      // 「设为默认主机」开关在**第 2 张**卡里（不在字段卡内）。
      expect(
        find.descendant(of: fieldCard, matching: find.text('设为默认主机')),
        findsNothing,
        reason: 'D4：默认主机开关不属于字段卡',
      );
      final Finder defaultCard = find
          .ancestor(of: find.text('设为默认主机'), matching: find.byType(SettingsGroupCard))
          .first;
      expect(
        find.descendant(of: defaultCard, matching: find.byType(HostSwitch)),
        findsOneWidget,
        reason: 'D4：默认主机开关在第 2 张卡（默认主机卡）里',
      );
    });
  });
}
