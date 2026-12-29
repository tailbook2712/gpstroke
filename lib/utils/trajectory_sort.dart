import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

import '../trajectory.dart';

/// 作品の制作の軌跡一覧の並び順（#64）
enum TrajectorySortOrder {
  /// 記録日時の新しい順
  newest('新しい順', '新しい順'),

  /// 記録日時の古い順
  oldest('古い順', '古い順'),

  /// 距離の長い順
  longest('長い順', '距離が長い順'),

  /// 距離の短い順
  shortest('短い順', '距離が短い順'),

  /// 現在地から近い順
  nearest('近い順', '現在地から近い順');

  const TrajectorySortOrder(this.label, this.menuLabel);

  /// 並び順のボタンに出す短い名前
  final String label;

  /// メニューに出す名前
  final String menuLabel;

  /// 距離で並べるか（タイルに日付ではなく距離を出す）
  bool get isByDistance => this == longest || this == shortest;
}

/// [trajectories] を [order] の順に並べた新しいリストを返す
///
/// 近い順（[TrajectorySortOrder.nearest]）では、[distanceFromHere]（現在地から
/// 軌跡までの距離）で並べる。[distanceFromHere] が無いときは、新しい順にする。
/// 値が同じ軌跡は、新しい順、さらに ID の順にして、並びが揺れないようにする
List<Trajectory> sortTrajectories(
  Iterable<Trajectory> trajectories,
  TrajectorySortOrder order, {
  double Function(Trajectory trajectory)? distanceFromHere,
}) {
  int byNewest(Trajectory a, Trajectory b) {
    final byDate = b.startedAt.compareTo(a.startedAt);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  }

  final Comparator<Trajectory> compare;
  switch (order) {
    case TrajectorySortOrder.newest:
      compare = byNewest;
    case TrajectorySortOrder.oldest:
      compare = (a, b) {
        final byDate = a.startedAt.compareTo(b.startedAt);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      };
    case TrajectorySortOrder.longest:
      compare = (a, b) {
        final byLength = b.distanceKm.compareTo(a.distanceKm);
        return byLength != 0 ? byLength : byNewest(a, b);
      };
    case TrajectorySortOrder.shortest:
      compare = (a, b) {
        final byLength = a.distanceKm.compareTo(b.distanceKm);
        return byLength != 0 ? byLength : byNewest(a, b);
      };
    case TrajectorySortOrder.nearest:
      if (distanceFromHere == null) {
        compare = byNewest;
      } else {
        // 並べ替えの比較のたびに距離を求めないよう、先に 1 回ずつ求める
        final distances = {
          for (final trajectory in trajectories)
            trajectory.id: distanceFromHere(trajectory),
        };
        compare = (a, b) {
          final byDistance = distances[a.id]!.compareTo(distances[b.id]!);
          return byDistance != 0 ? byDistance : byNewest(a, b);
        };
      }
  }
  return trajectories.toList()..sort(compare);
}

/// 地点（[latitude], [longitude]）から軌跡までの距離（m）
///
/// 軌跡の点のうち、地点にいちばん近い点までの距離にする。長い軌跡でも、
/// 近くを通っていれば近いとみなすため（軌跡の中心からの距離にすると、
/// 近くから歩き始めた長い軌跡が遠くなる）
double distanceToTrajectoryMeters(
    List<Position> points, double latitude, double longitude) {
  if (points.isEmpty) return double.infinity;

  // いちばん近い点は、平面とみなした近似の距離で探す（点が多いと、
  // 全点で球面の距離を求めるのは重いため）。数 km の範囲なら順位はほぼ変わらない
  final lonScale = math.cos(latitude * math.pi / 180);
  Position nearest = points.first;
  var nearestSquared = double.infinity;
  for (final point in points) {
    final dLat = point.latitude - latitude;
    final dLon = (point.longitude - longitude) * lonScale;
    final squared = dLat * dLat + dLon * dLon;
    if (squared < nearestSquared) {
      nearestSquared = squared;
      nearest = point;
    }
  }
  return Geolocator.distanceBetween(
      latitude, longitude, nearest.latitude, nearest.longitude);
}
