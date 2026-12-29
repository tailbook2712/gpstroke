import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:walk_tracker_app/trajectory.dart';
import 'package:walk_tracker_app/utils/trajectory_sort.dart';

Position _position(double latitude, double longitude, DateTime timestamp) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp,
    accuracy: 0.0,
    altitude: 0.0,
    altitudeAccuracy: 0.0,
    heading: 0.0,
    headingAccuracy: 0.0,
    speed: 0.0,
    speedAccuracy: 0.0,
  );
}

/// [latitudes] の点を、同じ経度の上に南北に並べた軌跡
Trajectory _trajectory(
  String id, {
  required DateTime startedAt,
  double distanceKm = 1.0,
  List<double> latitudes = const [41.77],
  double longitude = 140.72,
}) {
  return Trajectory(
    id: id,
    source: TrajectorySource.gps,
    points: [
      for (var i = 0; i < latitudes.length; i++)
        _position(latitudes[i], longitude,
            startedAt.add(Duration(minutes: i))),
    ],
    distanceKm: distanceKm,
    steps: 0,
  );
}

List<String> _ids(List<Trajectory> trajectories) =>
    trajectories.map((t) => t.id).toList();

void main() {
  final day1 = DateTime.utc(2026, 12, 1, 9);
  final day2 = DateTime.utc(2026, 12, 2, 9);
  final day3 = DateTime.utc(2026, 12, 3, 9);

  group('sortTrajectories', () {
    final trajectories = [
      _trajectory('b', startedAt: day2, distanceKm: 5.0),
      _trajectory('a', startedAt: day1, distanceKm: 1.5),
      _trajectory('c', startedAt: day3, distanceKm: 3.0),
    ];

    test('新しい順は記録日時の新しいものから', () {
      expect(
          _ids(sortTrajectories(trajectories, TrajectorySortOrder.newest)),
          ['c', 'b', 'a']);
    });

    test('古い順は記録日時の古いものから', () {
      expect(
          _ids(sortTrajectories(trajectories, TrajectorySortOrder.oldest)),
          ['a', 'b', 'c']);
    });

    test('長い順・短い順は距離で並べる', () {
      expect(
          _ids(sortTrajectories(trajectories, TrajectorySortOrder.longest)),
          ['b', 'c', 'a']);
      expect(
          _ids(sortTrajectories(trajectories, TrajectorySortOrder.shortest)),
          ['a', 'c', 'b']);
    });

    test('近い順は現在地からの距離で並べる', () {
      final distances = {'a': 300.0, 'b': 50.0, 'c': 1200.0};
      expect(
        _ids(sortTrajectories(trajectories, TrajectorySortOrder.nearest,
            distanceFromHere: (t) => distances[t.id]!)),
        ['b', 'a', 'c'],
      );
    });

    test('近い順でも現在地からの距離が無ければ、新しい順にする', () {
      expect(
          _ids(sortTrajectories(trajectories, TrajectorySortOrder.nearest)),
          ['c', 'b', 'a']);
    });

    test('値が同じ軌跡は、新しい順、さらに ID の順にする', () {
      final sameLength = [
        _trajectory('y', startedAt: day1, distanceKm: 2.0),
        _trajectory('x', startedAt: day1, distanceKm: 2.0),
        _trajectory('z', startedAt: day2, distanceKm: 2.0),
      ];
      expect(
          _ids(sortTrajectories(sameLength, TrajectorySortOrder.longest)),
          ['z', 'x', 'y']);
      expect(
          _ids(sortTrajectories(sameLength, TrajectorySortOrder.oldest)),
          ['x', 'y', 'z']);
    });

    test('元のリストは並べ替えない', () {
      final original = _ids(trajectories);
      sortTrajectories(trajectories, TrajectorySortOrder.longest);
      expect(_ids(trajectories), original);
    });
  });

  group('distanceToTrajectoryMeters', () {
    test('軌跡の上の地点なら 0', () {
      final trajectory =
          _trajectory('a', startedAt: day1, latitudes: [41.77, 41.78, 41.79]);
      expect(
          distanceToTrajectoryMeters(trajectory.points, 41.78, 140.72), 0.0);
    });

    test('軌跡の中でいちばん近い点までの距離にする', () {
      // 北へ約 2.2 km 歩いた軌跡。地点は真ん中の点の東、約 830 m
      final trajectory =
          _trajectory('a', startedAt: day1, latitudes: [41.77, 41.78, 41.79]);
      final distance =
          distanceToTrajectoryMeters(trajectory.points, 41.78, 140.73);
      expect(distance,
          closeTo(Geolocator.distanceBetween(41.78, 140.73, 41.78, 140.72), 1));
    });

    test('近くを通る長い軌跡は、中心が近い短い軌跡より近くなる', () {
      // 地点のすぐそばから北へ 10 km ほど歩いた軌跡と、地点の 1 km ほど南の短い軌跡
      final long = _trajectory('long',
          startedAt: day1, latitudes: [41.7701, 41.82, 41.87]);
      final short =
          _trajectory('short', startedAt: day1, latitudes: [41.761, 41.760]);
      expect(
        _ids(sortTrajectories([short, long], TrajectorySortOrder.nearest,
            distanceFromHere: (t) =>
                distanceToTrajectoryMeters(t.points, 41.77, 140.72))),
        ['long', 'short'],
      );
    });
  });
}
