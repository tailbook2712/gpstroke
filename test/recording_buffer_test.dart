import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:walk_tracker_app/utils/recording_buffer.dart';

Position _position(double latitude, int sec) => Position(
      latitude: latitude,
      longitude: 135.0,
      timestamp: DateTime.utc(2026, 12, 29, 10).add(Duration(seconds: sec)),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 1.4,
      speedAccuracy: 0,
    );

void main() {
  test('一時保存した位置の列を、同じ順・同じ位置と時刻で戻す', () {
    final positions = [_position(35.0, 0), _position(35.001, 10)];
    final restored =
        decodeBufferedPositions(positions.map(encodeBufferedPosition).toList());
    expect(restored.length, 2);
    for (var i = 0; i < positions.length; i++) {
      expect(restored[i].latitude, positions[i].latitude);
      expect(restored[i].longitude, positions[i].longitude);
      expect(restored[i].timestamp, positions[i].timestamp);
    }
  });

  test('以前の版の区間の始まりの印があっても、1 本の列として戻す', () {
    final buffer = [
      encodeBufferedPosition(_position(35.0, 0)),
      encodeBufferedPosition(_position(35.001, 10)),
      jsonEncode({
        'latitude': 35.05,
        'longitude': 135.0,
        'timestamp': DateTime.utc(2026, 12, 29, 10, 5).toIso8601String(),
        'segmentStart': true,
      }),
    ];
    final restored = decodeBufferedPositions(buffer);
    expect(restored.map((p) => p.latitude), [35.0, 35.001, 35.05]);
  });

  test('空の一時保存からは空の列を戻す', () {
    expect(decodeBufferedPositions(const []), isEmpty);
  });
}
