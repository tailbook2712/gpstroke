/// 余白（デザイン定義書の「余白・角丸・影 > 余白」）。4 の倍数で決める
abstract final class AppSpacing {
  /// アイコンと文字の間
  static const double xs = 4;

  /// 関係のある要素の間
  static const double sm = 8;

  /// カードの中の要素の間
  static const double md = 12;

  /// 画面の左右の余白、カードの内側
  static const double lg = 16;

  /// まとまりの間
  static const double xl = 24;

  /// 大きな区切り
  static const double xxl = 32;
}

/// 角丸（デザイン定義書の「余白・角丸・影 > 角丸」。Material 3 の shape scale）
///
/// ボタン・タブの選択表示の「高さの半分」（full）は、StadiumBorder を使う
abstract final class AppRadius {
  /// 入力欄
  static const double extraSmall = 4;

  /// チップ、小さなサムネイル
  static const double small = 8;

  /// カード、作品の画像
  static const double medium = 12;

  /// FAB、大きなカード
  static const double large = 16;

  /// ダイアログ、ボトムシートの上辺
  static const double extraLarge = 28;
}
