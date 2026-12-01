/// 画面に出す数の書き方（デザイン定義書の「文言 > 文体と句読点」）
///
/// 数字と単位の間は半角スペースにする
library;

import 'package:intl/intl.dart';

/// 距離（km）を「1.23 km」にする（小数 2 桁）
String formatDistanceKm(double km) => '${km.toStringAsFixed(2)} km';

/// 歩数を「1,234 歩」にする
String formatSteps(int steps) => '${NumberFormat.decimalPattern('ja').format(steps)} 歩';

/// 経過時間を「0:12:34」（時間:分:秒）にする
String formatElapsed(Duration elapsed) {
  final seconds = elapsed.isNegative ? 0 : elapsed.inSeconds;
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
