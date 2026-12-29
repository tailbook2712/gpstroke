/// 軌跡をどのように記録したか（運用評価で、制作の過程を分析するために残す）
///
/// 軌跡のドキュメント（`users/{userId}/trajectories/{id}`）に、Trajectory の項目と
/// 並べて保存する（TrajectoryStore.add）。アプリはこの項目を読まない。
/// 値の無い項目は保存しないため、この項目を足す前に保存した軌跡には無い。
/// ```
/// recordingMode       'free' | 'routeFollow'  アプリで記録したときのモード
/// routeSuggestionId   string  ルート追従モードでなぞったルートの、ルート提案の ID
///                             （操作の記録の route_suggested などと結びつける）
/// savedRouteId        number  ルート追従モードでなぞったルートの、保存したルートの ID
///                             （端末内のデータベースの ID）
/// importMethod        'healthkit' | 'garminApi' | 'file'  取り込んだ方法
/// ```
class TrajectoryRecordInfo {
  static const String freeMode = 'free';
  static const String routeFollowMode = 'routeFollow';

  /// ヘルスケア（Apple Watch など）から同期した
  static const String importHealthKit = 'healthkit';

  /// Garmin のサーバーから同期した（開発者の端末だけ）
  static const String importGarminApi = 'garminApi';

  /// ファイル（TCX・FIT・ZIP）から読み込んだ
  static const String importFile = 'file';

  /// アプリで記録したときのモード（[freeMode] か [routeFollowMode]）
  final String? recordingMode;

  /// ルート追従モードでなぞったルートの、ルート提案の ID
  final String? routeSuggestionId;

  /// ルート追従モードでなぞったルートの、保存したルートの ID
  final int? savedRouteId;

  /// 取り込んだ方法（[importHealthKit]・[importGarminApi]・[importFile]）
  final String? importMethod;

  const TrajectoryRecordInfo({
    this.recordingMode,
    this.routeSuggestionId,
    this.savedRouteId,
    this.importMethod,
  });

  /// アプリで記録を始めるときの記録のしかた
  ///
  /// ルート追従モードのときは、なぞるルートの ID を、ルートの情報
  /// （[routeMetadata]。ルート提案や保存したルートの一覧から渡される）から取る
  factory TrajectoryRecordInfo.recording({
    required bool followsRoute,
    Map<String, dynamic>? routeMetadata,
  }) {
    // 型が違っても記録を止めないよう、型を確かめてから取る
    final suggestionId = routeMetadata?['routeSuggestionId'];
    final savedRouteId = routeMetadata?['savedRouteId'];
    return TrajectoryRecordInfo(
      recordingMode: followsRoute ? routeFollowMode : freeMode,
      routeSuggestionId:
          followsRoute && suggestionId is String ? suggestionId : null,
      savedRouteId:
          followsRoute && savedRouteId is num ? savedRouteId.toInt() : null,
    );
  }

  /// 取り込む軌跡の記録のしかた
  ///
  /// [healthKitIds] はヘルスケアから同期したもの、[garminApiIds] は Garmin の
  /// サーバーから同期したものの ID。どちらでもなければファイルから読み込んだもの
  factory TrajectoryRecordInfo.imported(
    String trajectoryId, {
    required Set<String> healthKitIds,
    required Set<String> garminApiIds,
  }) {
    return TrajectoryRecordInfo(
      importMethod: healthKitIds.contains(trajectoryId)
          ? importHealthKit
          : garminApiIds.contains(trajectoryId)
              ? importGarminApi
              : importFile,
    );
  }

  /// 保存する項目（値の無い項目は入れない）。記録中の一時保存にも使う
  Map<String, dynamic> toMap() => {
        if (recordingMode != null) 'recordingMode': recordingMode,
        if (routeSuggestionId != null) 'routeSuggestionId': routeSuggestionId,
        if (savedRouteId != null) 'savedRouteId': savedRouteId,
        if (importMethod != null) 'importMethod': importMethod,
      };

  /// [toMap] で保存したものから戻す。型の違う項目は無かったものとする
  factory TrajectoryRecordInfo.fromMap(Map<String, dynamic> map) {
    String? text(String key) => map[key] is String ? map[key] as String : null;
    return TrajectoryRecordInfo(
      recordingMode: text('recordingMode'),
      routeSuggestionId: text('routeSuggestionId'),
      savedRouteId: (map['savedRouteId'] is num)
          ? (map['savedRouteId'] as num).toInt()
          : null,
      importMethod: text('importMethod'),
    );
  }
}
