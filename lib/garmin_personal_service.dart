import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

import 'fit_parser.dart';
import 'tcx_parser.dart';

/// FIT ファイルを軌跡のデータにする処理（テストで差し替える）
typedef GarminFitParser = GarminActivityData? Function(
    Uint8List bytes, double userHeightCm);

/// Garmin の Personal API で、最近のアクティビティを取る（#184）
///
/// Personal API は本人のデータだけに使えるもので、ほかの利用者には使えない。
/// 開発者が自分の端末で、自分のアクティビティを軌跡として入れるためのもの。
/// キーはビルドのときに `--dart-define=GARMIN_PERSONAL_API_KEY=...` で渡し、
/// 配るビルドには入れない（キーが無いビルドでは、軌跡のインポートに Garmin のタブを出さない）
class GarminPersonalService {
  GarminPersonalService({
    http.Client? client,
    String apiKey = _buildApiKey,
    GarminFitParser? parseFit,
    DateTime Function()? now,
  })  : _client = client ?? http.Client(),
        _apiKey = apiKey,
        _parseFit = parseFit ??
            ((bytes, height) =>
                FitParser.parseFitFile(bytes, userHeightCm: height)),
        _now = now ?? DateTime.now;

  static const String _buildApiKey =
      String.fromEnvironment('GARMIN_PERSONAL_API_KEY');

  /// このビルドで Garmin のインポートを使えるか（キーを渡してビルドしたときだけ）
  static const bool isEnabled = _buildApiKey != '';

  static const String _host = 'https://personal.connectapi.garmin.com';
  static const String _tokenPath =
      '/personalapitoken-service/personal-api/personal-api-key/token';

  final http.Client _client;
  final String _apiKey;
  final GarminFitParser _parseFit;
  final DateTime Function() _now;

  String? _token;
  DateTime? _tokenExpiresAt;

  /// 直近 [days] 日のアクティビティのうち、座標のあるものを新しい順に返す
  Future<List<GarminActivityData>> fetchRecentActivities({
    required double userHeightCm,
    int days = 30,
  }) {
    final today = _now();
    return fetchActivities(
      userHeightCm: userHeightCm,
      from: today.subtract(Duration(days: days)),
      to: today,
    );
  }

  /// [from] から [to] まで（日付で見て、両端を含む）のアクティビティのうち、
  /// 座標のあるものを新しい順に返す
  ///
  /// 座標の無いもの（トレッドミルなど）は、一覧の段階で外して FIT ファイルを取らない
  Future<List<GarminActivityData>> fetchActivities({
    required double userHeightCm,
    required DateTime from,
    required DateTime to,
  }) async {
    final summaries = await _listActivities(from: from, to: to);
    final activities = <GarminActivityData>[];
    for (final summary in summaries) {
      if (summary['startLatitude'] == null) continue;
      final id = summary['activityId'];
      if (id is! int) continue;
      final fit = await _downloadFit(id);
      if (fit == null) continue;
      final activity = _parseFit(fit, userHeightCm);
      if (activity != null && activity.positions.length >= 2) {
        activities.add(activity);
      }
    }
    activities.sort((a, b) => b.recordDate.compareTo(a.recordDate));
    return activities;
  }

  /// アクセストークン（24 時間有効）。切れる少し前に取り直す
  Future<String> _accessToken() async {
    final token = _token;
    final expiresAt = _tokenExpiresAt;
    if (token != null && expiresAt != null && _now().isBefore(expiresAt)) {
      return token;
    }
    final response = await _client.post(
      Uri.parse('$_host$_tokenPath'),
      headers: {'Accept': '*/*', 'Authorization': 'ApiKey $_apiKey'},
    );
    if (response.statusCode != 200) {
      throw GarminPersonalException(
          'トークンを取れませんでした（HTTP ${response.statusCode}）');
    }
    final newToken = response.body.trim();
    _token = newToken;
    _tokenExpiresAt = _now().add(const Duration(hours: 23));
    return newToken;
  }

  /// 一覧の 1 回分の件数。これだけ返ってきたら、続きがあるとみなして次を読む
  static const int _pageSize = 100;

  Future<List<Map<String, dynamic>>> _listActivities({
    required DateTime from,
    required DateTime to,
  }) async {
    String date(DateTime d) => d.toIso8601String().substring(0, 10);
    final summaries = <Map<String, dynamic>>[];
    // 念のため、続きを読むのは 10 回（1,000 件）まで
    for (var page = 0; page < 10; page++) {
      final uri = Uri.parse(
              '$_host/activitylist-service/activities/search/activities')
          .replace(queryParameters: {
        'start': '${page * _pageSize}',
        'limit': '$_pageSize',
        'startDate': date(from),
        'endDate': date(to),
      });
      final response = await _client.get(uri, headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${await _accessToken()}',
      });
      if (response.statusCode != 200) {
        throw GarminPersonalException(
            'アクティビティの一覧を取れませんでした（HTTP ${response.statusCode}）');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) break;
      summaries.addAll(decoded.whereType<Map<String, dynamic>>());
      if (decoded.length < _pageSize) break;
    }
    return summaries;
  }

  /// アクティビティの FIT ファイル（zip で届くので中身を取り出す）。無ければ null
  Future<Uint8List?> _downloadFit(int activityId) async {
    final response = await _client.get(
      Uri.parse('$_host/download-service/files/activity/$activityId'),
      headers: {
        // octet-stream だけを受け付けると 406 になるため、zip を明示する
        'Accept': 'application/zip, application/x-zip-compressed, */*',
        'Authorization': 'Bearer ${await _accessToken()}',
      },
    );
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    final bytes = response.bodyBytes;
    // zip（先頭が PK）なら、中の .fit を取り出す
    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive.files) {
        if (file.isFile && file.name.toLowerCase().endsWith('.fit')) {
          return Uint8List.fromList(file.content);
        }
      }
      return null;
    }
    return bytes;
  }
}

class GarminPersonalException implements Exception {
  GarminPersonalException(this.message);
  final String message;

  @override
  String toString() => message;
}
