import 'dart:math';

const _idChars =
    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

/// 推測されにくいランダムな ID（英数字 20 文字。Firestore の自動の ID と同じ長さ）
///
/// 制作の回・ルート提案など、操作の記録を結びつける ID に使う
String generateRandomId({Random? random}) {
  final rng = random ?? Random.secure();
  return List.generate(20, (_) => _idChars[rng.nextInt(_idChars.length)])
      .join();
}
