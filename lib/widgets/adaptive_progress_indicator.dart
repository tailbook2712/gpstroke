import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 色を指定できる読み込み中の印（iOS では iOS の回る印、それ以外は Material の円）
///
/// Flutter の `CircularProgressIndicator.adaptive` は、iOS では色の指定
/// （valueColor・color）を使わず、灰色の印になる。グラデーションの上など、
/// 印の色を変えたいところでは、この部品を使う
class AdaptiveProgressIndicator extends StatelessWidget {
  const AdaptiveProgressIndicator({super.key, this.color});

  /// 印の色（null のときは標準の色）
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return switch (Theme.of(context).platform) {
      TargetPlatform.iOS ||
      TargetPlatform.macOS =>
        CupertinoActivityIndicator(color: color),
      _ => CircularProgressIndicator(color: color),
    };
  }
}
