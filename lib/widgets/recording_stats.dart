import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../utils/display_format.dart';

/// 記録中の距離・歩数・経過時間
///
/// 記録画面の下の、モードの切り替え（フリー・ルート）があった場所に、同じ幅で出す。
/// 地図を隠す面積を抑えるため、数字は titleMedium、名前は labelSmall にする
class RecordingStats extends StatelessWidget {
  const RecordingStats({
    super.key,
    required this.distanceKm,
    required this.steps,
    required this.stepsLabel,
    required this.elapsed,
    required this.width,
  });

  final double distanceKm;
  final int steps;

  /// 歩数の名前（推定しているときは「推定歩数」）
  final String stepsLabel;

  final Duration elapsed;

  /// 表示の幅（モードの切り替えと同じにする）
  final double width;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Widget stat(String label, String value) => Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 文字を大きくしても、桁が増えてもはみ出さないよう、収まらなければ縮める
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: textTheme.labelSmall
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        );

    return Material(
      color: colorScheme.surface,
      elevation: 3,
      shape: const StadiumBorder(),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              vertical: AppSpacing.sm, horizontal: AppSpacing.md),
          child: Row(
            children: [
              stat('距離', formatDistanceKm(distanceKm)),
              stat(stepsLabel, formatSteps(steps)),
              stat('時間', formatElapsed(elapsed)),
            ],
          ),
        ),
      ),
    );
  }
}
