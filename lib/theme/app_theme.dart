import 'package:flutter/material.dart';

import 'app_colors.dart';

/// アプリ全体のテーマ（値はデザイン定義書と同じにする）
///
/// 色・文字・形は Material 3 に沿う。各画面は `Theme.of(context)` から読み、
/// 色や文字の大きさを直接書かない。
///
/// - 色: 基本の色 [seed] から ColorScheme.fromSeed（標準の tonalSpot）で、
///   役割ごとの色をライト・ダークとも作る。Material 3 に無い色は [AppColors]
/// - 文字: Material 3 の文字の役割（type scale）をそのまま使う
/// - 形: Material 3 の標準（ボタンは高さ 40・角丸は高さの半分、カードは 12、
///   ダイアログとボトムシートは 28）をそのまま使う
abstract final class AppTheme {
  /// 基本の色（今の軌跡の青。定義書の「色 > カラーパレット」）
  static const Color seed = Color(0xFF2196F3);

  /// アプリの顔にあたる見た目（ログイン画面の背景・オンボーディングのアイコン）の
  /// グラデーション。基本の色から深い青へ。ロゴとアプリアイコンが決まるまで使う
  static const List<Color> brandGradientColors = [
    seed,
    Color(0xFF1976D2),
    Color(0xFF1565C0),
  ];

  /// [brandGradientColors] の上に置く文字やアイコンの色（ライト・ダークで変えない）
  static const Color onBrand = Color(0xFFFFFFFF);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final colorScheme =
        ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    return ThemeData(
      colorScheme: colorScheme,
      // タイトルは中央寄せ（iOS の標準に合わせる。定義書の「ナビゲーション」）
      appBarTheme: const AppBarTheme(centerTitle: true),
      // スナックバーは画面から浮いた形（定義書の「通知」）
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      extensions: [
        brightness == Brightness.light ? AppColors.light : AppColors.dark,
      ],
    );
  }
}
