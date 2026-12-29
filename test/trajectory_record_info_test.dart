import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/trajectory_record_info.dart';

void main() {
  group('TrajectoryRecordInfo.recording', () {
    test('ルート追従モードなら、なぞるルートの ID をルートの情報から取る', () {
      final info = TrajectoryRecordInfo.recording(
        followsRoute: true,
        routeMetadata: {
          'distance': 1200.0,
          'name': '家の近く',
          'routeSuggestionId': 'suggestion1',
          'savedRouteId': 3,
        },
      );
      // ルートの名前と座標は入れない
      expect(info.toMap(), {
        'recordingMode': 'routeFollow',
        'routeSuggestionId': 'suggestion1',
        'savedRouteId': 3,
      });
    });

    test('フリーモードなら、ルートが設定されていてもルートの ID は入れない', () {
      final info = TrajectoryRecordInfo.recording(
        followsRoute: false,
        routeMetadata: {'routeSuggestionId': 'suggestion1', 'savedRouteId': 3},
      );
      expect(info.toMap(), {'recordingMode': 'free'});
    });

    test('ルートの情報の型が違っても、止めずにその項目を入れない', () {
      final info = TrajectoryRecordInfo.recording(
        followsRoute: true,
        routeMetadata: {'routeSuggestionId': 12, 'savedRouteId': '3'},
      );
      expect(info.toMap(), {'recordingMode': 'routeFollow'});
    });
  });

  group('TrajectoryRecordInfo.imported', () {
    test('ヘルスケア・Garmin のサーバー・ファイルを取り込み方で分ける', () {
      String method(String id) => TrajectoryRecordInfo.imported(
            id,
            healthKitIds: {'garmin_1'},
            garminApiIds: {'garmin_2'},
          ).importMethod!;
      expect(method('garmin_1'), 'healthkit');
      expect(method('garmin_2'), 'garminApi');
      expect(method('garmin_3'), 'file');
    });

    test('取り込み方だけを保存する', () {
      final info = TrajectoryRecordInfo.imported(
        'garmin_3',
        healthKitIds: const {},
        garminApiIds: const {},
      );
      expect(info.toMap(), {'importMethod': 'file'});
    });
  });

  test('一時保存したものから戻せる。型の違う項目は無かったものとする', () {
    const info = TrajectoryRecordInfo(
      recordingMode: 'routeFollow',
      routeSuggestionId: 'suggestion1',
      savedRouteId: 3,
    );
    expect(TrajectoryRecordInfo.fromMap(info.toMap()).toMap(), info.toMap());
    expect(
      TrajectoryRecordInfo.fromMap({
        'recordingMode': 1,
        'routeSuggestionId': 'suggestion1',
        'savedRouteId': 'x',
      }).toMap(),
      {'routeSuggestionId': 'suggestion1'},
    );
    // 前の版で一時保存した、記録のまとまりの ID は読まない
    expect(
      TrajectoryRecordInfo.fromMap(
          {'recordingMode': 'free', 'recordingSessionId': 'session1'}).toMap(),
      {'recordingMode': 'free'},
    );
  });
}
