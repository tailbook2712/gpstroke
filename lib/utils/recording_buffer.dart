import 'dart:convert';

import 'package:geolocator/geolocator.dart';

/// 記録中の位置を、端末内に一時保存するときの 1 点の文字列
///
/// 記録の途中でアプリが終了したときに、次に開いたときに復元するために使う
String encodeBufferedPosition(Position position) => jsonEncode({
      'latitude': position.latitude,
      'longitude': position.longitude,
      'timestamp': position.timestamp.toIso8601String(),
    });

/// 一時保存した位置の列を戻す（形式が壊れていれば FormatException などを投げる）
///
/// 以前の版は、乗り物での移動を挟んだところに区間の始まりの印（segmentStart）を
/// 付けていた。今は 1 回の記録を 1 本の軌跡にするため、印は見ない
List<Position> decodeBufferedPositions(List<String> buffer) {
  return [
    for (final raw in buffer) _decode(jsonDecode(raw) as Map<String, dynamic>),
  ];
}

Position _decode(Map<String, dynamic> pos) => Position(
      latitude: (pos['latitude'] as num).toDouble(),
      longitude: (pos['longitude'] as num).toDouble(),
      timestamp:
          DateTime.tryParse(pos['timestamp'] as String) ?? DateTime.now(),
      accuracy: 0.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
