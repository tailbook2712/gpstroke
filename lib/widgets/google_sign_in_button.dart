import 'package:flutter/material.dart';

/// 「Google でログイン」のボタン（Google のブランドガイドラインに沿う）
///
/// https://developers.google.com/identity/branding-guidelines
/// - テーマは light（白の塗り・#747775 の 1px の枠線・#1F1F1F の文字）。Google が決めた
///   色なので、アプリのテーマの色にはせず、ライト・ダークでも変えない
/// - Google の「G」は、ガイドラインのページにある正式な多色のマーク（g-logo.png）を
///   そのまま使い、色や縦横の比率を変えない（assets/images/google_g_logo.png）
/// - 文字は「Sign in with Google」の日本語。大きさと太さはガイドラインの 14/20・Medium
///   （テーマの labelLarge と同じ）。書体は、アプリにフォントを入れない決まりのため
///   OS の標準フォント（ガイドラインは Google Sans）
/// - 余白（左・マークと文字の間・右）は、iOS が 16・12・16、Android が 12・10・12
/// - 形は、ほかのボタンと同じく角の丸いピル型
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  /// ボタンの文字
  static const String label = 'Google でログイン';

  /// Google の「G」の画像
  static const String logoAsset = 'assets/images/google_g_logo.png';

  // Google が決めた色（light のテーマ）
  static const Color fillColor = Color(0xFFFFFFFF);
  static const Color strokeColor = Color(0xFF747775);
  static const Color textColor = Color(0xFF1F1F1F);

  static const double _logoSize = 20;
  static const double _height = 48;

  @override
  Widget build(BuildContext context) {
    final isApple = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    final (left, gap, right) = isApple ? (16.0, 12.0, 16.0) : (12.0, 10.0, 12.0);

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: fillColor,
        foregroundColor: textColor,
        side: const BorderSide(color: strokeColor),
        shape: const StadiumBorder(),
        minimumSize: const Size.fromHeight(_height),
        padding: EdgeInsets.only(left: left, right: right),
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: _logoSize,
            child: Image.asset(logoAsset, fit: BoxFit.contain),
          ),
          SizedBox(width: gap),
          const Flexible(
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
