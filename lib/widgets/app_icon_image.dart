import 'package:flutter/widgets.dart';

/// アプリアイコン（ホーム画面と同じ絵）を、iOS と同じ割合の角丸で出す
///
/// ログイン画面・登録画面とオンボーディングの「ようこそ」で使う
/// （定義書の「ブランド > アプリの中のアイコン」）。
/// 飾りなので読み上げには出さない（すぐ近くに画面の見出しがあるため）。
class AppIconImage extends StatelessWidget {
  const AppIconImage({super.key, required this.size});

  /// 画像（ホーム画面のアイコンと同じ絵。512 × 512）
  static const String asset = 'assets/images/app_icon.png';

  /// 角の丸みの割合（iOS のアプリアイコンと同じ。一辺の 22.37%）
  static const double cornerRatio = 0.2237;

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(size * cornerRatio),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
    );
  }
}
