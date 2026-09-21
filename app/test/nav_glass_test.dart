import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

void main() {
  test('玻璃底色与页面底色同族但不同色（保证可区分又不偏离主体色）', () {
    expect(AppTokens.navGlassTint, isNot(AppTokens.bg));
    expect(AppTokens.navGlassTint, isNot(AppTokens.surface));
  });

  test('玻璃不透明度处于"可见但不遮挡"区间（0.35–0.70）', () {
    expect(AppTokens.navGlassAlpha, greaterThanOrEqualTo(0.35));
    expect(AppTokens.navGlassAlpha, lessThanOrEqualTo(0.70));
  });

  test('玻璃合成在页面底色上存在可感知亮度差（>= 8）', () {
    int luma(int r, int g, int b) => ((r * 299 + g * 587 + b * 114) ~/ 1000);

    final a = AppTokens.navGlassAlpha;
    int blend(int tint, int bg) => (tint * a + bg * (1 - a)).round();

    final t = AppTokens.navGlassTint;
    final bg = AppTokens.bg;
    final tr = (t.r * 255).round();
    final tg = (t.g * 255).round();
    final tb = (t.b * 255).round();
    final br = (bg.r * 255).round();
    final bgc = (bg.g * 255).round();
    final bb = (bg.b * 255).round();
    final blended = luma(blend(tr, br), blend(tg, bgc), blend(tb, bb));
    final base = luma(br, bgc, bb);

    expect((blended - base).abs(), greaterThanOrEqualTo(8),
        reason: '玻璃与页面底色亮度差过小，会看不出悬浮效果');
  });

  test('描边足够淡（不成硬边）但存在（0.10–0.40）', () {
    expect(AppTokens.navGlassBorderAlpha, greaterThanOrEqualTo(0.10));
    expect(AppTokens.navGlassBorderAlpha, lessThanOrEqualTo(0.40));
  });
}
