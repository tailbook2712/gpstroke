import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:walk_tracker_app/garmin_personal_service.dart';
import 'package:walk_tracker_app/tcx_parser.dart';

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

/// アクティビティの ID ごとに FIT ファイルの代わりのバイト列を返す zip を作る
Uint8List _zip(int activityId) {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes(
        '${activityId}_ACTIVITY.fit', Uint8List.fromList([activityId % 256])));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// 一覧の 1 件（API の項目名のまま）
Map<String, dynamic> _summary(int id, {bool hasGps = true}) => {
      'activityId': id,
      'activityName': 'run $id',
      'activityType': {'typeKey': hasGps ? 'running' : 'treadmill_running'},
      'startLatitude': hasGps ? 41.8 : null,
      'distance': 5000.0,
    };

void main() {
  final now = DateTime(2026, 12, 11, 12);

  // バイト列の 1 バイト目を ID の下位 8 ビットとして、記録日時の違うアクティビティにする
  GarminActivityData? fakeParser(Uint8List bytes, double height) {
    final day = bytes.first;
    final start = DateTime.utc(2026, 12, 1).add(Duration(days: day));
    return GarminActivityData(
      activityName: 'ランニング',
      positions: [
        _position(41.8, 140.7, start),
        _position(41.81, 140.71, start.add(const Duration(minutes: 1))),
      ],
      recordDate: start,
      distance: 1.2,
      steps: 100,
    );
  }

  test('キーでトークンを取り、座標のあるアクティビティだけ FIT を取って新しい順に返す', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path.endsWith('/personal-api-key/token')) {
        return http.Response('jwt-token\n', 200);
      }
      if (path.endsWith('/search/activities')) {
        return http.Response(
            jsonEncode([
              _summary(3),
              _summary(2, hasGps: false),
              _summary(5),
            ]),
            200);
      }
      final id = int.parse(path.split('/').last);
      return http.Response.bytes(_zip(id), 200,
          headers: {'content-type': 'application/x-zip-compressed'});
    });

    final service = GarminPersonalService(
        client: client, apiKey: 'test-key', parseFit: fakeParser, now: () => now);
    final activities = await service.fetchRecentActivities(userHeightCm: 170);

    // 新しい順（5 日 → 3 日）。座標の無い 2 は FIT を取らない
    expect(activities.map((a) => a.recordDate.day), [6, 4]);
    final downloaded = requests
        .where((r) => r.url.path.contains('/download-service/'))
        .map((r) => r.url.pathSegments.last);
    expect(downloaded, ['3', '5']);

    // トークンはキーで取り、ほかの呼び出しは Bearer で送る
    final tokenRequest = requests.first;
    expect(tokenRequest.method, 'POST');
    expect(tokenRequest.headers['Authorization'], 'ApiKey test-key');
    expect(
        requests.skip(1).every((r) => r.headers['Authorization'] == 'Bearer jwt-token'),
        isTrue);
    // トークンは 1 回だけ取る
    expect(requests.where((r) => r.url.path.endsWith('/token')).length, 1);

    // 一覧は直近 30 日
    final list = requests.firstWhere((r) => r.url.path.endsWith('/search/activities'));
    expect(list.url.queryParameters['startDate'], '2026-11-11');
    expect(list.url.queryParameters['endDate'], '2026-12-11');
  });

  test('トークンを取れなければ、例外にする', () async {
    final client = MockClient((request) async => http.Response('', 401));
    final service = GarminPersonalService(
        client: client, apiKey: 'bad-key', parseFit: fakeParser, now: () => now);
    expect(service.fetchRecentActivities(userHeightCm: 170),
        throwsA(isA<GarminPersonalException>()));
  });

  test('読めない FIT や 2 点未満のものは外す', () async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/token')) return http.Response('t', 200);
      if (path.endsWith('/search/activities')) {
        return http.Response(jsonEncode([_summary(1), _summary(7)]), 200);
      }
      final id = int.parse(path.split('/').last);
      // 7 は中身の無い返事
      return id == 7 ? http.Response('', 404) : http.Response.bytes(_zip(id), 200);
    });
    final service = GarminPersonalService(
      client: client,
      apiKey: 'k',
      // 1 は 1 点だけのアクティビティ
      parseFit: (bytes, h) => GarminActivityData(
        activityName: 'ウォーキング',
        positions: [_position(41.8, 140.7, DateTime.utc(2026, 12, 2))],
        recordDate: DateTime.utc(2026, 12, 2),
        distance: 0.1,
        steps: 10,
      ),
      now: () => now,
    );
    expect(await service.fetchRecentActivities(userHeightCm: 170), isEmpty);
  });

  test('期間を指定して取り、100 件ちょうどなら続きを読む', () async {
    final listRequests = <Uri>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/token')) return http.Response('t', 200);
      if (path.endsWith('/search/activities')) {
        listRequests.add(request.url);
        final start = int.parse(request.url.queryParameters['start']!);
        // 1 回目は座標の無いもの 100 件、2 回目は座標のあるもの 1 件
        final page = start == 0
            ? [for (var i = 0; i < 100; i++) _summary(1000 + i, hasGps: false)]
            : [_summary(9)];
        return http.Response(jsonEncode(page), 200);
      }
      final id = int.parse(path.split('/').last);
      return http.Response.bytes(_zip(id), 200);
    });
    final service = GarminPersonalService(
        client: client, apiKey: 'k', parseFit: fakeParser, now: () => now);

    final activities = await service.fetchActivities(
      userHeightCm: 170,
      from: DateTime(2026, 9, 10),
      to: DateTime(2026, 10, 10),
    );

    expect(activities.map((a) => a.recordDate.day), [10]);
    expect(listRequests.map((u) => u.queryParameters['start']), ['0', '100']);
    expect(listRequests.first.queryParameters['startDate'], '2026-09-10');
    expect(listRequests.first.queryParameters['endDate'], '2026-10-10');
  });

  test('キーを渡さずにビルドしたときは使えない', () {
    expect(GarminPersonalService.isEnabled, isFalse);
  });
}
