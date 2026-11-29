import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 実行時の許可を求める（実装は Android: MainActivity.kt、iOS: PermissionsChannel.swift）
///
/// - Android: AndroidManifest.xml に書くだけでは有効にならない権限を、ユーザーに許可を求めて
///   有効にする
/// - iOS: 歩数に必要な「モーションとフィットネス」の許可を確かめる（まだ尋ねていなければ
///   許可を求める）。通知はこのクラスでは扱わず、許可済みとして返す
class RuntimePermissions {
  static const _channel = MethodChannel('gpstroke/permissions');

  /// 歩数を数えること（Android 10 以降の「身体活動」、iOS の「モーションとフィットネス」）
  static const activityRecognition = 'activityRecognition';

  /// 通知の表示（Android 13 以降で必要）
  static const notification = 'notification';

  /// 権限を要求し、権限名 → 許可されたか を返す
  static Future<Map<String, bool>> request(List<String> permissions) async {
    try {
      final result = await _channel.invokeMapMethod<String, bool>(
        'request',
        {'permissions': permissions},
      );
      return {for (final p in permissions) p: result?[p] ?? false};
    } on PlatformException catch (e) {
      debugPrint('権限リクエストに失敗: $e');
      return {for (final p in permissions) p: false};
    } on MissingPluginException catch (e) {
      // チャネルが無い環境（テストなど）
      debugPrint('権限リクエストのチャネルがありません: $e');
      return {for (final p in permissions) p: false};
    }
  }
}
