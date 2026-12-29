import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../auth_service.dart';
import '../utils/random_id.dart';

/// 操作の記録の種類（type の値）
///
/// 項目の一覧は、研究のリポジトリの説明（記録の形）に書く
abstract final class OperationEvent {
  // ─── 制作の回の中（creationSessionId と seq が付く） ───
  static const creationStarted = 'creation_started';
  static const creationEnded = 'creation_ended';
  static const strokePlaced = 'stroke_placed';
  static const strokeRemoved = 'stroke_removed';
  static const strokeMoved = 'stroke_moved';
  static const strokeRotated = 'stroke_rotated';
  static const layerOrderChanged = 'layer_order_changed';
  static const strokeDragStarted = 'stroke_drag_started';
  static const strokeDragCancelled = 'stroke_drag_cancelled';
  static const trajectoryMapViewed = 'trajectory_map_viewed';
  static const trajectoryListSorted = 'trajectory_list_sorted';
  static const guideImageSet = 'guide_image_set';
  static const guideImageVisibilityChanged = 'guide_image_visibility_changed';
  static const guideImageMoved = 'guide_image_moved';
  static const guideImageLockedChanged = 'guide_image_locked_changed';
  static const guideImageOpacityChanged = 'guide_image_opacity_changed';
  static const routeSketchStarted = 'route_sketch_started';
  static const routeSketchCancelled = 'route_sketch_cancelled';
  static const routeSketchSubmitted = 'route_sketch_submitted';
  static const routeSuggested = 'route_suggested';
  static const routeSuggestionFailed = 'route_suggestion_failed';
  static const routeSaved = 'route_saved';
  static const routeWalkChosen = 'route_walk_chosen';
  static const routeSuggestionClosed = 'route_suggestion_closed';
  static const routeWalkCancelled = 'route_walk_cancelled';
  static const draftSaved = 'draft_saved';
  static const artworkSaved = 'artwork_saved';
  static const appPaused = 'app_paused';
  static const appResumed = 'app_resumed';

  // ─── 消したとき（制作の回の外。消した下書き・作品の所に書く） ───
  static const draftDeleted = 'draft_deleted';
  static const artworkDeleted = 'artwork_deleted';
}

/// 操作の記録 1 件を書き込む先
abstract class OperationLogSink {
  /// 作品 [artworkId] の所に、記録 [event] を書く
  void write(String userId, String artworkId, Map<String, dynamic> event);
}

/// Firestore の `users/{userId}/events/{artworkId}/logs/{自動の ID}` に書き込む
///
/// 作品ごとの文書（`users/{userId}/events/{artworkId}`）も置く。作品ごとの記録を
/// 見つけやすくするためのもので、項目は記録の形の版だけ。アプリを起動してから、
/// 初めてその作品の記録を書くときに書く。
/// 書き込みは待たない。オフラインのときは Firestore の端末内のキャッシュにたまり、
/// つながったときに送られる。失敗してもログに出すだけにする
class FirestoreOperationLogSink implements OperationLogSink {
  const FirestoreOperationLogSink();

  /// アプリを起動してから、作品ごとの文書を書いた作品（'ユーザー ID/作品 ID'）
  static final Set<String> _artworkDocsWritten = {};

  @override
  void write(String userId, String artworkId, Map<String, dynamic> event) {
    final artworkDoc = FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('events')
        .doc(artworkId);
    if (_artworkDocsWritten.add('$userId/$artworkId')) {
      artworkDoc.set({'schemaVersion': OperationLog.schemaVersion},
          SetOptions(merge: true)).then(
        (_) {},
        onError: (Object e) => debugPrint('操作の記録の作品の文書を書き込めませんでした: $e'),
      );
    }
    artworkDoc
        .collection('logs')
        .add({...event, 'serverAt': FieldValue.serverTimestamp()}).then(
      (_) {},
      onError: (Object e) => debugPrint('操作の記録を書き込めませんでした: $e'),
    );
  }
}

/// 操作の記録（運用評価で、制作の過程を作品ごとに分析するために残す）
///
/// - 作品ごとに `users/{userId}/events/{作品 ID}/logs/{自動の ID}` に 1 件ずつ書く
///   （firestore.rules で本人だけが読み書きできる場所。LegacyDataCleanup が消す表とは
///   名前が重ならない）。作品 ID はキャンバスを新しく始めたときに決めるので、
///   作品にならなかった制作の記録もある
/// - 書き込みは待たず、失敗しても画面には出さない。制作を止めない
/// - ログインしていないときは残さない
/// - 場所や個人が分かるもの（緯度経度、ルートの座標と名前、下絵、作品名などの
///   自由に書ける文字）は入れない。位置はキャンバスの上の座標（画面の座標）だけ
///
/// 1 件に必ず入る項目:
/// ```
/// type           string     記録の種類（OperationEvent）
/// clientAt       number     端末の時刻（エポックからのミリ秒）
/// serverAt       Timestamp  サーバーの時刻（書き込むときに付ける）
/// appVersion     string     アプリの版（'1.0.0+8'）。取れなかったときは入れない
/// schemaVersion  number     記録の形の版（[schemaVersion]）
/// ```
class OperationLog {
  OperationLog._();

  /// 記録の形の版（項目の意味を変えたら上げる）
  static const int schemaVersion = 1;

  /// 書き込む先（テストで差し替える）
  @visibleForTesting
  static OperationLogSink sink = const FirestoreOperationLogSink();

  /// ログイン中のユーザーの ID（テストで差し替える）
  @visibleForTesting
  static String? Function() currentUserId = () => AuthService().userId;

  /// 端末の時刻（テストで差し替える。制作の回の長さを求めるのにも使う）
  static DateTime Function() now = DateTime.now;

  static String? _appVersion;
  static Future<void>? _appVersionLoading;

  /// アプリの版を読み込んでおく（起動時に呼ぶ。待たなくてよい）
  static Future<void> prepare() =>
      _appVersionLoading ??= PackageInfo.fromPlatform().then(
        (info) => _appVersion = '${info.version}+${info.buildNumber}',
        onError: (Object e) => debugPrint('アプリの版を取得できませんでした: $e'),
      );

  /// テストで、アプリの版を決めておく
  @visibleForTesting
  static void setAppVersionForTesting(String? version) {
    _appVersion = version;
    _appVersionLoading = Future.value();
  }

  /// 記録を結びつける ID（制作の回・ルート提案）を作る
  static String newId() => generateRandomId();

  /// 作品 [artworkId] の所に、操作を 1 件記録する。値が null の項目は入れない
  static void log(String artworkId, String type,
      [Map<String, Object?> fields = const {}]) {
    try {
      final userId = currentUserId();
      if (userId == null) return;
      prepare();
      final event = <String, dynamic>{
        for (final entry in fields.entries)
          if (entry.value != null) entry.key: entry.value,
        'type': type,
        'clientAt': now().millisecondsSinceEpoch,
        'schemaVersion': schemaVersion,
        if (_appVersion != null) 'appVersion': _appVersion,
      };
      sink.write(userId, artworkId, event);
    } catch (e) {
      debugPrint('操作を記録できませんでした: $e');
    }
  }
}
