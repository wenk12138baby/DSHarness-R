/// 隐藏侧边栏 CSS / 注入脚本的纯字符串约束（0.1.5 F1 回退版）。
///
/// 这些断言不能证明「页面上真的看不见侧栏」（那要真机），但能保证注入的
/// 脚本本身合法、幂等标记存在、选择器没有写死某个版本的哈希前缀。
library;

import 'package:deepseek_harness_r/chat/dsh_webview.dart';
import 'package:deepseek_harness_r/shell/panel_scripts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('kHideSidebarCss', () {
    test('按子串匹配侧边栏列 / 遮罩，不写死哈希前缀', () {
      expect(kHideSidebarCss, contains('[class*="sidebarCol"]'));
      expect(kHideSidebarCss, contains('[class*="drawerMask"]'));
      // 哈希前缀 pI_x6G_ 属于某个具体版本，不应出现在选择器里。
      expect(kHideSidebarCss, isNot(contains('pI_x6G')));
    });

    // ── F1（0.1.5）：左上角图标整个藏掉，什么都不显示 ──────────────────
    test('F1：[data-shell-leading] 必须 display:none !important（退回 0.1.4 的行为）', () {
      // 规则是多行的，先归一空白再匹配整块。
      final String flat = kHideSidebarCss.replaceAll(RegExp(r'\s+'), ' ');
      expect(
        flat,
        contains('[data-shell-leading] { display: none !important; }'),
        reason: 'F1：官方左上角那个侧栏图标座位必须整个藏掉，什么都不显示',
      );
    });

    test('隐藏必须是 !important（官方是内联样式/组件类）', () {
      for (final String line in kHideSidebarCss.split('\n')) {
        if (line.contains('display: none')) {
          expect(line, contains('!important'), reason: '行：$line');
        }
      }
    });

    test('宽屏时把 frame 的 grid 轨道压掉', () {
      expect(kHideSidebarCss, contains('grid-template-columns'));
      expect(kHideSidebarCss, contains(':has(> [class*="sidebarCol"])'));
    });

    test('F1：不再自建兜底按钮的样式（kFallbackOpenerCss 已删）', () {
      expect(kHideSidebarCss, isNot(contains('__dshr_open_drawer__')));
    });
  });

  group('buildHideSidebarJs', () {
    test('CSS 被 JSON 编码进脚本（换行/引号不会破坏 JS 字面量）', () {
      final String js = buildHideSidebarJs();
      expect(js, contains('__dshr_hide_sidebar__'));
      expect(js, contains('createElement'));
      expect(js, isNot(contains('__DSH_R_CSS__')), reason: '占位符必须被替换');
      // JSON 编码后换行是 \n 转义，脚本里不会出现裸换行夹在字符串里。
      expect(js, contains(r'\n'));
      expect(js, contains(r'\"sidebarCol\"'));
    });

    test('多次调用结果一致（幂等注入依赖确定的内容比较）', () {
      expect(buildHideSidebarJs(), buildHideSidebarJs());
    });
  });

  // ── F1：脚本只注入 CSS，不再接管任何点击 ─────────────────────────────────
  group('F1 注入脚本只写样式', () {
    test('没有任何点击监听 / JS channel / 自建按钮', () {
      final String js = buildHideSidebarJs();
      // F1：U7 的三样东西全删 —— 真机上正是它们让两个图标都点不动。
      expect(js, isNot(contains('addEventListener')));
      expect(js, isNot(contains('__dshrOpenDrawer')));
      expect(js, isNot(contains('__dshr_open_drawer__')));
      expect(js, isNot(contains('data-sidebar-opener')));
      expect(js, isNot(contains('preventDefault')));
      // 只留「幂等写入 <style>」。
      expect(js, contains('__dshr_hide_sidebar__'));
      expect(js, contains("return 'ok'"));
    });
  });

  // ── B5：面板态探针 / 关面板脚本 ─────────────────────────────────────────
  group('B5 面板态 DOM 锚点', () {
    test('探针用官方 [data-global-panel]（AppFrame.tsx:48）', () {
      expect(kPanelOpenProbeJs, contains('[data-global-panel]'));
      expect(kPanelOpenProbeJs, contains('=== null ? 0 : 1'));
    });

    test('关面板 = 点会话行（navigation.ts:294 → replaceMain(reveal) → selectPanel(null)）', () {
      expect(kClosePanelJs, contains('[data-row-key^="session:"][aria-selected="true"]'));
      // 没有当前行时退回第一行，避免脚本什么都不做。
      expect(kClosePanelJs, contains('row = document.querySelector'));
      expect(kClosePanelJs, contains('row.click()'));
    });
  });
}
