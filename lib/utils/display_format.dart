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

/// 一覧に出す短い日付。今年なら「12/09」、去年以前なら「2025/12/09」にする
///
/// ほとんどが今年の軌跡なので年は省き、年をまたいでも見分けられるよう、
/// 今年でないときだけ年を付ける。年は端末の時刻で比べる。[now] はテスト用
String formatListDate(DateTime date, {DateTime? now}) {
  final local = date.toLocal();
  final current = (now ?? DateTime.now()).toLocal();
  return DateFormat(local.year == current.year ? 'MM/dd' : 'yyyy/MM/dd')
      .format(local);
}
