import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:walk_tracker_app/utils/trajectory_filter.dart';

final _t0 = DateTime(2026, 11, 22, 10);

/// 緯度方向に [meters] 進んだ点（1e-5 度 ≒ 1.11m）
Position _fix(double meters, int sec,
    {double speed = -1, double accuracy = 5}) {
  return Position(
    latitude: 35.0 + meters / 111195.0,
    longitude: 135.0,
    timestamp: _t0.add(Duration(seconds: sec)),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: speed,
    speedAccuracy: 0,
  );
}

void main() {
  test('記録した点の距離が累積される', () {
    final f = TrajectoryPointFilter();
    final out = [
      for (var i = 0; i < 5; i++) f.add(_fix(i * 10.0, i * 7, speed: 1.4)),
    ];
    expect(out.every((p) => p != null), isTrue);
    expect(out.first!.distanceMeters, 0);
    final total = out.fold<double>(0, (s, p) => s + p!.distanceMeters);
    expect(total, closeTo(40, 0.5));
  });

  test('精度の悪い測位は捨てる', () {
    final f = TrajectoryPointFilter();
    expect(f.add(_fix(0, 0, accuracy: 120)), isNull);
    expect(f.add(_fix(0, 1, accuracy: 5)), isNotNull);
  });

  test('速い移動を含んでも捨てずに、1 本の軌跡として続けて記録する', () {
    // 歩く → 車で 3 km（ドップラー速度 54 km/h）→ 渋滞 → 降りて歩く
    final fixes = [
      _fix(0, 0, speed: 1.4),
      _fix(10, 7, speed: 1.4),
      for (var i = 1; i <= 10; i++) _fix(10 + i * 300.0, 7 + i * 20, speed: 15),
      _fix(3020, 230, speed: 2),
      _fix(3030, 260, speed: 1.4),
    ];
    final f = TrajectoryPointFilter();
    final out = [for (final fix in fixes) f.add(fix)];
    expect(out.every((p) => p != null), isTrue);
    // 2 点目からは、直前の点からの距離で繋がる（区間に分けない）
    expect(out.skip(1).every((p) => p!.distanceMeters > 0), isTrue);
    // 一直線に進んだので、距離の合計は始点から終点までの距離に等しい
    final total = out.fold<double>(0, (s, p) => s + p!.distanceMeters);
    final straight = Geolocator.distanceBetween(fixes.first.latitude,
        fixes.first.longitude, fixes.last.latitude, fixes.last.longitude);
    expect(total, closeTo(straight, 0.5));
    expect(straight, greaterThan(3000));
  });

  test('ドップラー速度が無く、距離÷時間で速い移動も記録する', () {
    final f = TrajectoryPointFilter();
    expect(f.add(_fix(0, 0)), isNotNull);
    // 10 秒で 200m = 72 km/h
    final p = f.add(_fix(200, 10));
    expect(p, isNotNull);
    expect(p!.distanceMeters, closeTo(200, 0.5));
  });

  test('ノイズ程度の移動は捨て、次の点は最後に記録した点からの距離にする', () {
    final f = TrajectoryPointFilter();
    f.add(_fix(0, 0, speed: 0.5));
    expect(f.add(_fix(1, 5, speed: 0.5)), isNull);
    expect(f.add(_fix(5, 10, speed: 0.5))!.distanceMeters, closeTo(5, 0.1));
  });
}
