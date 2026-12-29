/// 歩数計や記録ファイルから歩数が分からないときに、距離と身長から歩数を推定する
///
/// アプリでの記録（歩数計を使えない・許可されていない）、記録の復元（歩数が残っていない）、
/// ファイル・ヘルスケアからの取り込み（歩数が記録されていない）で使う。
/// 推定した歩数は、軌跡に `stepsEstimated` の印を付けて保存する。
library;

import 'package:shared_preferences/shared_preferences.dart';

/// 身長（cm）を保存する SharedPreferences のキー（取り込み画面で入力する）
const String userHeightPrefKey = 'user_height_cm';

/// 身長が未入力のときに使う値（cm）
const double defaultUserHeightCm = 170.0;

/// 保存された身長（cm）を読む。未入力なら [defaultUserHeightCm]
Future<double> loadUserHeightCm() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getDouble(userHeightPrefKey) ?? defaultUserHeightCm;
}

/// 身長（cm）から歩幅（m）を求める（歩幅 = 身長 × 0.413）
double strideLengthMeters(double heightCm) => 0.413 * (heightCm / 100);

/// 距離（m）と身長（cm）から歩数を推定する
int estimateSteps(double distanceMeters, double heightCm) {
  final stride = strideLengthMeters(heightCm);
  if (stride <= 0 || distanceMeters <= 0) return 0;
  return (distanceMeters / stride).floor();
}
