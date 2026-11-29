import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:geolocator/geolocator.dart';

import 'artwork.dart';
import 'artwork_store.dart';
import 'auth_service.dart';
import 'trajectory.dart';
import 'trajectory_store.dart';
import 'utils/polyline_codec.dart';
import 'utils/utils.dart';

/// 作品共有機能
///
/// 作品のスライドショーをアプリ未使用者でもブラウザで再生できるように、
/// 作品データを Firestore のトップレベルコレクション `shared_artworks` に
/// 書き出し、共有ページ（`https://gpstroke.web.app/s/{shareId}`）への
/// リンクを生成する。
///
/// 共有ページは Firebase Hosting から Cloud Functions（functions/src/index.ts）に
/// 渡され、Functions が `shared_artworks/{shareId}` を管理者の権限で読んで、
/// 共有データと OGP の meta タグを埋め込んだ HTML を返す。そのため、
/// 共有データを一般に読ませる必要はない（firestore.rules を参照）。
class ArtworkShareService {
  /// 共有ページのベース URL（Firebase Hosting のサイト gpstroke）
  static const String shareBaseUrl = 'https://gpstroke.web.app/s/';

  /// 共有データを保存する Firestore コレクション名
  static const String collectionName = 'shared_artworks';

  /// 共有データのスキーマバージョン（共有ページ側と合わせる）
  ///
  /// 2: 地図を公開しない共有（showLocation: false のとき、緯度経度の代わりに shape）と、
  ///    各ストロークの重なり順（layer）・配置日時（placedAt）を追加
  static const int payloadVersion = 2;

  final FirebaseFirestore _db;
  final AuthService _authService;

  ArtworkShareService({
    FirebaseFirestore? firestore,
    AuthService? authService,
  })  : _db = firestore ?? FirebaseFirestore.instance,
        _authService = authService ?? AuthService();

  /// 共有 ID から共有ページの URL を組み立てる
  static String buildShareUrl(String shareId) => '$shareBaseUrl$shareId';

  /// ユーザー ID と作品 ID から導いた共有 ID（URL 安全な 20 文字）。
  ///
  /// 以前は共有 ID をこの方法で作っていた。同じ作品は何度共有しても同じ ID に
  /// なるため、共有を止めても、もう一度共有すると以前のリンクがまた見られてしまう。
  /// 今はランダムな ID（[generateShareId]）で共有し、この ID は、共有 ID を
  /// 作品に保存していなかった頃の共有データを止める・消すときだけに使う
  static String deriveShareId({
    required String ownerUid,
    required String artworkKey,
  }) {
    final digest = sha256.convert(utf8.encode('gpstroke-share:$ownerUid:$artworkKey'));
    return base64UrlEncode(digest.bytes.sublist(0, 15)); // 15 bytes → 20 文字
  }

  /// 推測されにくいランダムな共有 ID を生成する（英数字 20 文字）
  static String generateShareId({Random? random}) {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = random ?? Random.secure();
    return List.generate(20, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// 作品のキャンバスの状態（Artwork.toCanvasData）から共有 ID を決める。
  ///
  /// 共有中の作品（共有 ID を保存済み）はその ID を使い、同じリンクのままにする。
  /// 共有していない作品（共有を止めた作品を含む）は、新しいランダムな ID にする
  static String resolveShareId(Map<String, dynamic> data) {
    final meta = (data['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
    final existing = meta['shareId'] as String?;
    if (existing != null && existing.isNotEmpty) return existing;
    return generateShareId();
  }

  /// 作品の共有リンクを生成する。
  ///
  /// 1. 作品が参照している軌跡を読み、キャンバスの状態を組み立てる
  /// 2. 各ストロークの記録日時・歩数・距離を補完し、記録順に並べた共有データを作る
  /// 3. Firestore の `shared_artworks/{shareId}` に保存する
  /// 4. 共有 ID と地図を公開したかを作品に保存する（共有中は同じリンクを使い、共有の停止や
  ///    作品の削除のときに共有データを消すため）
  ///
  /// [showLocation] は共有ページで歩いた場所（地図）を公開するか。省略したときは作品に保存した
  /// 設定（[Artwork.sharesLocation]）を使う。共有中の作品では同じリンクのページが書き換わる
  Future<ArtworkShareResult> shareArtwork(Artwork artwork,
      {bool? showLocation}) async {
    final uid = _authService.userId;
    if (uid == null) {
      throw StateError('作品を共有するにはログインが必要です');
    }

    // 同じ画面で共有し直す場合に備え、共有 ID を保存した後の作品を使う
    final current = await ArtworkStore.get(artwork.id) ?? artwork;
    final trajectories = <String, Trajectory>{};
    for (final stroke in current.strokes) {
      final trajectory = await TrajectoryStore.get(stroke.trajectoryId);
      if (trajectory != null) trajectories[trajectory.id] = trajectory;
    }
    final data = current.toCanvasData(trajectories);
    final shareId = resolveShareId(data);
    final show = showLocation ?? current.sharesLocation;

    final payload = await buildSharePayload(
      data,
      shareId: shareId,
      ownerUid: uid,
      detailsLookup: _lookupTrajectoryDetails,
      showLocation: show,
    );
    // 診断用: 共有データのサイズ（Firestore のドキュメント上限は 1 MiB）
    final int payloadBytes = utf8.encode(jsonEncode(payload)).length;
    final int totalPoints = (payload['strokes'] as List)
        .fold<int>(0, (sum, s) => sum + ((s as Map)['pointCount'] as int));
    print('📤 共有データ: shareId=$shareId, ストローク=${payload['strokeCount']}, '
        '座標点=$totalPoints, 地図=${show ? '公開' : '非公開'}, '
        'サイズ=${(payloadBytes / 1024).toStringAsFixed(1)} KB');
    if (payloadBytes > 1000 * 1024) {
      throw StateError(
          '作品のデータが大きすぎて共有できません（${(payloadBytes / 1024).toStringAsFixed(0)} KB）');
    }

    // 書き込み前にサーバーへの到達性を確認（オフラインなら書き込みは完了しない）
    final probe = Stopwatch()..start();
    try {
      await _db
          .collection(collectionName)
          .doc(shareId)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      print('📡 Firestore サーバーに到達 (${probe.elapsedMilliseconds} ms)');
    } on TimeoutException {
      print('📡 Firestore サーバー到達確認がタイムアウト (${probe.elapsedMilliseconds} ms)');
      throw StateError('Firestore に接続できません。Wi-Fi をモバイル通信に切り替えるなど、通信経路を変えて再度お試しください');
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') {
        print('📡 Firestore サーバーに到達できません: ${e.message}');
        throw StateError('Firestore に接続できません。Wi-Fi をモバイル通信に切り替えるなど、通信経路を変えて再度お試しください');
      }
      // permission-denied など到達はしているエラーはそのまま書き込みへ進める
      print('📡 Firestore 到達確認: ${e.code}（続行）');
    }

    payload['sharedAt'] = FieldValue.serverTimestamp();

    // オフライン時は Firestore が書き込みをキューに溜めて完了を待ち続けるため、
    // 一定時間で打ち切ってユーザーに通信環境の確認を促す
    final stopwatch = Stopwatch()..start();
    try {
      await _db
          .collection(collectionName)
          .doc(shareId)
          .set(payload)
          .timeout(const Duration(seconds: 60));
      print('✅ 共有データを保存しました (${stopwatch.elapsedMilliseconds} ms)');
    } on TimeoutException {
      print('⏱️ 共有データの保存がタイムアウト (${stopwatch.elapsedMilliseconds} ms)');
      throw StateError('サーバーに接続できませんでした。通信環境を確認して再度お試しください');
    } on FirebaseException catch (e) {
      print('❌ 共有データの保存に失敗: ${e.code} ${e.message}');
      rethrow;
    }

    // 共有 ID を作品に保存して、再共有時に同じリンクを再利用する
    await ArtworkStore.setShareId(current.id, shareId, showLocation: show);

    return ArtworkShareResult(
      shareId: shareId,
      url: buildShareUrl(shareId),
      artworkName: payload['artworkName'] as String,
      showLocation: show,
    );
  }

  /// 作品ファイルの meta に記録されたストローク情報が不完全な場合に、
  /// 保存されている軌跡から記録日時・歩数・距離を補完する
  Future<Map<String, dynamic>?> _lookupTrajectoryDetails(String groupId) async {
    try {
      final trajectory = await TrajectoryStore.get(groupId);
      if (trajectory == null) return null;
      return {
        'date': trajectory.startedAt.toUtc().toIso8601String(),
        'steps': trajectory.steps,
        'distance': trajectory.distanceKm,
      };
    } catch (e) {
      print('❌ 共有用ストローク情報の取得に失敗: $groupId, $e');
      return null;
    }
  }

  /// キャンバス状態 JSON から共有データ（Firestore ドキュメント）を組み立てる。
  ///
  /// Firestore や DB に依存しない純粋な変換処理として切り出してあり、
  /// [detailsLookup] で記録日時・歩数・距離の補完手段を差し替えられる。
  ///
  /// [showLocation] が false のときは、歩いた場所が分からないよう緯度経度を入れず、
  /// 各ストロークの形だけ（[normalizedShape]）を入れる。共有ページは地図を出さない。
  ///
  /// 生成されるデータ:
  /// ```
  /// {
  ///   version, shareId, ownerUid, artworkId, artworkName, createdAt,
  ///   canvasWidth, canvasHeight, strokeCount, totalSteps, totalDistance,
  ///   showLocation,
  ///   strokes: [
  ///     { polyline（地図を公開するとき）または shape（公開しないとき）,
  ///       pointCount, x, y, scale, rotation, layer, placedAt,
  ///       groupId, date, steps, distance }
  ///   ]  // 記録日時の古い順（layer は作品の重なり順。0 が一番奥）
  /// }
  /// ```
  static Future<Map<String, dynamic>> buildSharePayload(
    Map<String, dynamic> data, {
    required String shareId,
    required String ownerUid,
    Future<Map<String, dynamic>?> Function(String groupId)? detailsLookup,
    DateTime? now,
    bool showLocation = true,
  }) async {
    final meta = (data['meta'] as Map<String, dynamic>?) ?? <String, dynamic>{};

    final canvasWidth = _toDouble(data['canvasWidth']) ??
        _toDouble((data['actualCanvasSize'] as Map?)?['width']);
    final canvasHeight = _toDouble(data['canvasHeight']) ??
        _toDouble((data['actualCanvasSize'] as Map?)?['height']);
    if (canvasWidth == null || canvasHeight == null) {
      throw const FormatException('作品ファイルにキャンバスサイズが含まれていません');
    }

    final trajectories = (data['trajectories'] as List<dynamic>? ?? const []);
    if (trajectories.isEmpty) {
      throw const FormatException('作品にストロークが含まれていません');
    }

    final strokes = <Map<String, dynamic>>[];
    final items = trajectories.cast<Map<String, dynamic>>().toList();
    for (var layer = 0; layer < items.length; layer++) {
      final item = items[layer];
      final positions = (item['positions'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .toList();
      if (positions.isEmpty) continue;

      // キャンバス上の位置（新形式: 絶対座標 / 旧形式: 相対座標）
      final position = (item['position'] as Map<String, dynamic>?) ?? const {};
      double x, y;
      if (position.containsKey('absoluteX') &&
          position.containsKey('absoluteY')) {
        x = _toDouble(position['absoluteX'])!;
        y = _toDouble(position['absoluteY'])!;
      } else {
        x = (_toDouble(position['dx']) ?? 0.5) * canvasWidth;
        y = (_toDouble(position['dy']) ?? 0.5) * canvasHeight;
      }

      // ストロークの詳細情報（groupId / 記録日時 / 歩数 / 距離）
      final details =
          (item['details'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      String groupId = (details['groupId'] as String?) ?? '';
      if (groupId.isEmpty) {
        groupId = generateGroupId(positions.map(_toPosition).toList());
      }

      String date = (details['date'] as String?) ?? '';
      int steps = _toInt(details['steps']) ?? 0;
      double distance = _toDouble(details['distance']) ?? 0.0;

      final needsLookup = date.isEmpty || (steps == 0 && distance == 0.0);
      if (needsLookup && detailsLookup != null) {
        final record = await detailsLookup(groupId);
        if (record != null) {
          if (date.isEmpty) date = (record['date'] as String?) ?? '';
          if (steps == 0) steps = _toInt(record['steps']) ?? 0;
          if (distance == 0.0) distance = _toDouble(record['distance']) ?? 0.0;
        }
      }

      // アプリの詳細画面と同様に、表示用の記録日時は先頭座標のタイムスタンプを優先する
      final firstTimestamp = positions.first['timestamp'] as String?;
      if (firstTimestamp != null && firstTimestamp.isNotEmpty) {
        date = firstTimestamp;
      }

      strokes.add({
        if (showLocation)
          'polyline': encodePolyline(positions)
        else
          'shape': encodePolyline(normalizedShape(positions)),
        'pointCount': positions.length,
        'x': x,
        'y': y,
        'scale': _toDouble(item['scale']) ?? 1.0,
        'rotation': _toDouble(item['rotation']) ?? 0.0,
        'layer': layer,
        'placedAt': item['placedAt'] as String?,
        'groupId': groupId,
        'date': date,
        'steps': steps,
        'distance': distance,
      });
    }

    // 記録日時の古い順に並べる（日時不明のものは末尾）
    strokes.sort((a, b) {
      final da = DateTime.tryParse(a['date'] as String);
      final db = DateTime.tryParse(b['date'] as String);
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return da.compareTo(db);
    });

    final totalSteps =
        strokes.fold<int>(0, (total, s) => total + (s['steps'] as int));
    final totalDistance =
        strokes.fold<double>(
            0.0, (total, s) => total + (s['distance'] as double));

    return {
      'version': payloadVersion,
      'shareId': shareId,
      'ownerUid': ownerUid,
      'artworkId': (meta['artworkId'] as String?) ?? '',
      'artworkName': (meta['artworkName'] as String?)?.trim().isNotEmpty == true
          ? (meta['artworkName'] as String).trim()
          : '無題の作品',
      'createdAt': (meta['createdAt'] as String?) ??
          (now ?? DateTime.now()).toIso8601String(),
      'canvasWidth': canvasWidth,
      'canvasHeight': canvasHeight,
      'strokeCount': strokes.length,
      'totalSteps': totalSteps,
      'totalDistance': totalDistance,
      'showLocation': showLocation,
      'strokes': strokes,
    };
  }

  /// 緯度経度の列を、場所の分からない形だけの座標にする
  ///
  /// 共有ページと同じくメルカトル図法で平面にしてから、左下を 0、長い辺の長さを 1 に
  /// そろえる（縦横の比は保つ）。結果は encodePolyline に渡せるよう、
  /// latitude に縦（北が大きい）、longitude に横の値を入れる
  static List<Map<String, double>> normalizedShape(
      List<Map<String, dynamic>> positions) {
    final points = [
      for (final p in positions)
        (
          x: (_toDouble(p['longitude']) ?? 0.0) * pi / 180.0,
          y: log(tan(pi / 4 + (_toDouble(p['latitude']) ?? 0.0) * pi / 360.0)),
        ),
    ];
    if (points.isEmpty) return const [];
    final minX = points.map((p) => p.x).reduce(min);
    final maxX = points.map((p) => p.x).reduce(max);
    final minY = points.map((p) => p.y).reduce(min);
    final maxY = points.map((p) => p.y).reduce(max);
    final extent = max(maxX - minX, maxY - minY);
    final unit = extent > 0 ? extent : 1.0;
    return [
      for (final p in points)
        {'latitude': (p.y - minY) / unit, 'longitude': (p.x - minX) / unit},
    ];
  }

  static Position _toPosition(Map<String, dynamic> pos) {
    return Position(
      latitude: _toDouble(pos['latitude'])!,
      longitude: _toDouble(pos['longitude'])!,
      timestamp:
          DateTime.tryParse(pos['timestamp'] as String? ?? '') ?? DateTime.now(),
      accuracy: 0.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
  }

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

/// 共有リンク生成の結果
class ArtworkShareResult {
  final String shareId;
  final String url;
  final String artworkName;

  /// 共有ページで歩いた場所（地図）を公開しているか
  final bool showLocation;

  const ArtworkShareResult({
    required this.shareId,
    required this.url,
    required this.artworkName,
    required this.showLocation,
  });

  /// SNS 共有用の本文
  String get shareText => '「$artworkName」\n'
      '歩いた軌跡を集めて描いた GPS アートです。\n'
      '${showLocation ? '各ストロークがいつ・どこで歩いたものか' : '各ストロークをいつ歩いたか'}'
      'をアニメーションで見られます。\n'
      '$url\n'
      '#GPStroke';
}
