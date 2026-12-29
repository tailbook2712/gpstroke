import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_colors.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';

void main() {
  group('AppTheme（値はデザイン定義書の「色」の章と同じ）', () {
    test('基本の色から、定義書に載せた役割ごとの色になる', () {
      final light = AppTheme.light().colorScheme;
      expect(light.brightness, Brightness.light);
      expect(light.primary, const Color(0xFF36618E));
      expect(light.primaryContainer, const Color(0xFFD1E4FF));
      expect(light.secondaryContainer, const Color(0xFFD7E3F7));
      expect(light.surface, const Color(0xFFF8F9FF));
      expect(light.onSurfaceVariant, const Color(0xFF43474E));
      expect(light.error, const Color(0xFFBA1A1A));

      final dark = AppTheme.dark().colorScheme;
      expect(dark.brightness, Brightness.dark);
      expect(dark.primary, const Color(0xFFA0CAFD));
      expect(dark.primaryContainer, const Color(0xFF194975));
      expect(dark.surface, const Color(0xFF111418));
      expect(dark.onSurfaceVariant, const Color(0xFFC3C7CF));
    });

    test('状態の色は、元の色から作った定義書の値になる', () {
      final light = AppTheme.light().extension<AppColors>()!;
      expect(light.success, const Color(0xFF3C6939));
      expect(light.successContainer, const Color(0xFFBCF0B4));
      expect(light.warning, const Color(0xFF835414));
      expect(light.warningContainer, const Color(0xFFFFDDBA));

      final dark = AppTheme.dark().extension<AppColors>()!;
      expect(dark.success, const Color(0xFFA1D39A));
      expect(dark.successContainer, const Color(0xFF245024));
      expect(dark.warning, const Color(0xFFF9BA72));
      expect(dark.warningContainer, const Color(0xFF663D00));
    });

    test('作品の色は今の値のまま、ライトとダークで変えない', () {
      final light = AppColors.light;
      final dark = AppColors.dark;
      expect(light.strokeNormal, const Color(0xFF2196F3));
      expect(light.strokeHighlight, const Color(0xFFF44336));
      expect(light.canvasBackground, const Color(0xFFEEEEEE));
      expect(light.slideshowBackground, const Color(0xFF111318));
      expect(light.onSlideshow, const Color(0xFFF2F2F2));
      expect(light.stepsAccent, const Color(0xFF64B5F6));
      expect(light.distanceAccent, const Color(0xFF81C784));
      expect(light.suggestedRoute, const Color(0xFF4CAF50));
      expect(light.strokeRotating, const Color(0xFFFF9800));
      expect(light.routeSketch, const Color(0xFFFF9800));
      expect(light.routeSketchStart, const Color(0xFF4CAF50));
      expect(light.routeSketchEnd, const Color(0xFFF44336));
      expect(light.canvasInk, const Color(0x8A000000));

      expect(dark.strokeNormal, light.strokeNormal);
      expect(dark.strokeHighlight, light.strokeHighlight);
      expect(dark.canvasBackground, light.canvasBackground);
      expect(dark.slideshowBackground, light.slideshowBackground);
      expect(dark.onSlideshow, light.onSlideshow);
      expect(dark.stepsAccent, light.stepsAccent);
      expect(dark.distanceAccent, light.distanceAccent);
      expect(dark.suggestedRoute, light.suggestedRoute);
      expect(dark.strokeRotating, light.strokeRotating);
      expect(dark.routeSketch, light.routeSketch);
      expect(dark.routeSketchStart, light.routeSketchStart);
      expect(dark.routeSketchEnd, light.routeSketchEnd);
      expect(dark.canvasInk, light.canvasInk);
    });

    test('AppBar のタイトルは中央寄せ、スナックバーは浮いた形', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        expect(theme.appBarTheme.centerTitle, isTrue);
        expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      }
    });

    testWidgets('画面からは context.appColors で、表示中のテーマの色を読める',
        (tester) async {
      late AppColors colors;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: Builder(builder: (context) {
          colors = context.appColors;
          return const SizedBox.shrink();
        }),
      ));
      expect(colors.success, AppColors.dark.success);
    });
  });
}
