import 'package:geolocator/geolocator.dart';

/// 記録として確定した 1 点
class RecordedPoint {
  final Position position;

  /// 直前に記録した点からの距離（m）。最初の点では 0。
  final double distanceMeters;

  const RecordedPoint({
    required this.position,
    required this.distanceMeters,
  });
}

/// GPS の生の測位結果から、軌跡として記録すべき点を選別するフィルタ。
///
/// - 精度の悪い測位（[maxAccuracyMeters] 超）は捨てる
/// - 直前に記録した点から [noiseThresholdMeters] 未満の移動は、ノイズとして捨てる
///
/// 移動の速さでは捨てない。歩くときに限らず、走る・自転車・乗り物を挟んだ移動も、
/// 1 回の記録を 1 本の軌跡として残す。
class TrajectoryPointFilter {
  /// 許容する水平精度（m）
  final double maxAccuracyMeters;

  /// これ未満の移動はノイズとして捨てる（m）
  final double noiseThresholdMeters;

  TrajectoryPointFilter({
    this.maxAccuracyMeters = 50,
    this.noiseThresholdMeters = 2,
  });

  Position? _lastRecorded;

  /// 測位結果を 1 件処理し、記録する点を返す。記録しないときは null
  RecordedPoint? add(Position fix) {
    // accuracy <= 0 は「不明」扱いで受け入れる
    if (fix.accuracy > maxAccuracyMeters) return null;

    final last = _lastRecorded;
    if (last == null) {
      _lastRecorded = fix;
      return RecordedPoint(position: fix, distanceMeters: 0);
    }

    final d = Geolocator.distanceBetween(
        last.latitude, last.longitude, fix.latitude, fix.longitude);
    if (d < noiseThresholdMeters) return null;

    _lastRecorded = fix;
    return RecordedPoint(position: fix, distanceMeters: d);
  }
}
