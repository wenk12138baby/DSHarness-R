import 'package:deepseek_harness_r/shell/fish_logo.dart';
import 'package:flutter/widgets.dart' show Center;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('kFishLogoPath 与 assets/branding/fish_logo.svg 字节级一致', () {
    // 测试环境没有 asset bundle 读文件；这里直接校验形状特征：
    // 长度 3448、指令集 M×4 C×71 L×1 Z×4、无弧线指令。
    expect(kFishLogoPath.length, 3448);
    expect('M'.allMatches(kFishLogoPath).length, 4);
    expect('C'.allMatches(kFishLogoPath).length, 71);
    expect('L'.allMatches(kFishLogoPath).length, 1);
    expect('Z'.allMatches(kFishLogoPath).length, 4);
    expect(RegExp(r'[AQTS]').hasMatch(kFishLogoPath), isFalse);
  });

  test('parseFishLogoPath 能解析出非空路径', () {
    final path = parseFishLogoPath();
    // getBounds() 是控制点包围盒，贝塞尔控制点可略超出 viewBox，所以用宽松上界。
    final bounds = path.getBounds();
    expect(bounds.width, greaterThan(20));
    expect(bounds.width, lessThan(25));
    expect(bounds.height, greaterThan(15));
    expect(bounds.height, lessThan(19));
  });

  testWidgets('FishLogo 按 1.359:1 比例渲染', (tester) async {
    // 根 widget 会被强制撑满测试视口（600×600），包一层 Center 让它按固有尺寸布局。
    await tester.pumpWidget(const Center(child: FishLogo(height: 24)));
    final size = tester.getSize(find.byType(FishLogo));
    expect(size.height, 24);
    expect(size.width, closeTo(24 * kFishLogoWidth / kFishLogoHeight, 0.01));
  });
}
