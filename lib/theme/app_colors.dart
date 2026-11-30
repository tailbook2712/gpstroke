import 'package:flutter/material.dart';

/// Material 3 の色の役割（ColorScheme）に無い色：状態の色と作品の色
///
/// 値はデザイン定義書の「色」の章と同じにする。
/// 画面からは `context.appColors` で読む（ライト・ダークに合わせた値になる）。
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.strokeNormal,
    required this.strokeHighlight,
    required this.canvasBackground,
    required this.slideshowBackground,
    required this.stepsAccent,
    required this.distanceAccent,
    required this.suggestedRoute,
  });

  /// 成功の色の元の色（緑）
  static const Color successSeed = Color(0xFF2E7D32);

  /// 注意の色の元の色（琥珀色。オレンジだと茶色寄りになり、error の赤とも近づくため）
  static const Color warningSeed = Color(0xFFFFA000);

  /// ライト用
  static final AppColors light = AppColors._fromBrightness(Brightness.light);

  /// ダーク用
  static final AppColors dark = AppColors._fromBrightness(Brightness.dark);

  /// 状態の色は、元の色から Material 3 と同じ計算（ColorScheme.fromSeed）で作り、
  /// その primary・onPrimary・primaryContainer・onPrimaryContainer を使う。
  /// 作品の色は、作品の見え方を変えないため、ライト・ダークで同じにする
  factory AppColors._fromBrightness(Brightness brightness) {
    final success =
        ColorScheme.fromSeed(seedColor: successSeed, brightness: brightness);
    final warning =
        ColorScheme.fromSeed(seedColor: warningSeed, brightness: brightness);
    return AppColors(
      success: success.primary,
      onSuccess: success.onPrimary,
      successContainer: success.primaryContainer,
      onSuccessContainer: success.onPrimaryContainer,
      warning: warning.primary,
      onWarning: warning.onPrimary,
      warningContainer: warning.primaryContainer,
      onWarningContainer: warning.onPrimaryContainer,
      strokeNormal: const Color(0xFF2196F3),
      strokeHighlight: const Color(0xFFF44336),
      canvasBackground: const Color(0xFFEEEEEE),
      slideshowBackground: const Color(0xFF111318),
      stepsAccent: const Color(0xFF64B5F6),
      distanceAccent: const Color(0xFF81C784),
      suggestedRoute: const Color(0xFF4CAF50),
    );
  }

  // ── 状態の色 ──

  /// 完了・共有中の印
  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;

  /// 注意（高速移動で記録を止めている など）
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;

  // ── 作品の色（ライト・ダークで変えない） ──

  /// キャンバス・地図上の軌跡
  final Color strokeNormal;

  /// スライドショーのハイライト
  final Color strokeHighlight;

  /// 作品のキャンバスの背景
  final Color canvasBackground;

  /// スライドショーの背景と操作パネル（共有ページの --bg と同じ）
  final Color slideshowBackground;

  /// 記録情報の歩数のアイコン
  final Color stepsAccent;

  /// 記録情報の距離のアイコン
  final Color distanceAccent;

  /// 地図に出す提案ルートの線（記録中の青い軌跡と分かれるよう緑にする）
  final Color suggestedRoute;

  @override
  AppColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? strokeNormal,
    Color? strokeHighlight,
    Color? canvasBackground,
    Color? slideshowBackground,
    Color? stepsAccent,
    Color? distanceAccent,
    Color? suggestedRoute,
  }) =>
      AppColors(
        success: success ?? this.success,
        onSuccess: onSuccess ?? this.onSuccess,
        successContainer: successContainer ?? this.successContainer,
        onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
        warning: warning ?? this.warning,
        onWarning: onWarning ?? this.onWarning,
        warningContainer: warningContainer ?? this.warningContainer,
        onWarningContainer: onWarningContainer ?? this.onWarningContainer,
        strokeNormal: strokeNormal ?? this.strokeNormal,
        strokeHighlight: strokeHighlight ?? this.strokeHighlight,
        canvasBackground: canvasBackground ?? this.canvasBackground,
        slideshowBackground: slideshowBackground ?? this.slideshowBackground,
        stepsAccent: stepsAccent ?? this.stepsAccent,
        distanceAccent: distanceAccent ?? this.distanceAccent,
        suggestedRoute: suggestedRoute ?? this.suggestedRoute,
      );

  /// ライトとダークを切り替えるときのアニメーション用
  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      success: mix(success, other.success),
      onSuccess: mix(onSuccess, other.onSuccess),
      successContainer: mix(successContainer, other.successContainer),
      onSuccessContainer: mix(onSuccessContainer, other.onSuccessContainer),
      warning: mix(warning, other.warning),
      onWarning: mix(onWarning, other.onWarning),
      warningContainer: mix(warningContainer, other.warningContainer),
      onWarningContainer: mix(onWarningContainer, other.onWarningContainer),
      strokeNormal: mix(strokeNormal, other.strokeNormal),
      strokeHighlight: mix(strokeHighlight, other.strokeHighlight),
      canvasBackground: mix(canvasBackground, other.canvasBackground),
      slideshowBackground: mix(slideshowBackground, other.slideshowBackground),
      stepsAccent: mix(stepsAccent, other.stepsAccent),
      distanceAccent: mix(distanceAccent, other.distanceAccent),
      suggestedRoute: mix(suggestedRoute, other.suggestedRoute),
    );
  }
}

/// `context.appColors` で状態の色と作品の色を読む
extension AppColorsContext on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
}
