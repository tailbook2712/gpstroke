import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walk_tracker_app/garmin_import_screen.dart';
import 'package:walk_tracker_app/garmin_personal_service.dart';
import 'package:walk_tracker_app/healthkit_service.dart';
import 'package:walk_tracker_app/tcx_parser.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/utils/display_format.dart';

/// ヘルスケアの代わり（接続はしておらず、接続するかはもう尋ねた状態）
class _FakeHealthKitService extends HealthKitService {
  _FakeHealthKitService({required this.available});

  final bool available;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> isConnected() async => false;

  @override
  Future<bool> hasShownConnectPrompt() async => true;
}

/// 頼まれた期間を覚えておく Garmin の代わり（アクティビティは返さない）
class _RecordingGarminService extends GarminPersonalService {
  _RecordingGarminService()
      : super(
            client: MockClient((_) async => http.Response('', 500)),
            apiKey: 'k');

  final List<({DateTime from, DateTime to})> calls = [];

  @override
  Future<List<GarminActivityData>> fetchActivities({
    required double userHeightCm,
    required DateTime from,
    required DateTime to,
  }) async {
    calls.add((from: from, to: to));
    return [];
  }
}

/// 決まったアクティビティを返す Garmin の代わり
class _ListGarminService extends GarminPersonalService {
  _ListGarminService(this.activities)
      : super(
            client: MockClient((_) async => http.Response('', 500)),
            apiKey: 'k');

  final List<GarminActivityData> activities;

  @override
  Future<List<GarminActivityData>> fetchActivities({
    required double userHeightCm,
    required DateTime from,
    required DateTime to,
  }) async =>
      activities;
}

GarminActivityData _activity(String name, DateTime recordDate) =>
    GarminActivityData(
      activityName: name,
      positions: const [],
      recordDate: recordDate,
      distance: 1.2,
      steps: 1500,
    );

Future<void> _open(WidgetTester tester,
    {required bool healthKit,
    GarminPersonalService? garmin,
    Set<String> savedGroupIds = const {}}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: GarminImportScreen(
      healthKitService: _FakeHealthKitService(available: healthKit),
      garminPersonalService: garmin,
      isTrajectorySaved: (groupId) async => savedGroupIds.contains(groupId),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Garmin のタブを開いて同期する
Future<void> _syncGarmin(WidgetTester tester) async {
  await tester.tap(find.text('Garmin'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('データを同期'));
  await tester.pumpAndSettle();
}

GarminPersonalService _garmin() => GarminPersonalService(
    client: MockClient((_) async => http.Response('', 500)), apiKey: 'k');

void main() {
  // コーチマークは見たことにして、画面だけを見る
  setUp(() => SharedPreferences.setMockInitialValues(
      {'coach_mark_import_shown': true}));

  testWidgets('Garmin を渡さなければ、今までどおり 2 つのタブ', (tester) async {
    await _open(tester, healthKit: true);
    expect(find.text('Apple Watch と同期'), findsOneWidget);
    expect(find.text('ファイルをインポート'), findsWidgets);
    expect(find.text('Garmin'), findsNothing);
  });

  testWidgets('Garmin を渡すと、短い名前の 3 つのタブになり、Garmin のタブで同期できる', (tester) async {
    await _open(tester, healthKit: true, garmin: _garmin());
    expect(find.text('Apple Watch'), findsOneWidget);
    expect(find.text('ファイル'), findsOneWidget);
    expect(find.text('Garmin'), findsOneWidget);

    await tester.tap(find.text('Garmin'));
    await tester.pumpAndSettle();
    expect(find.text('Garmin と同期'), findsOneWidget);
    expect(find.text('「データを同期」を押してください'), findsOneWidget);
  });

  testWidgets('ヘルスケアが使えない端末でも、Garmin を渡せばファイルと Garmin のタブになる', (tester) async {
    await _open(tester, healthKit: false, garmin: _garmin());
    expect(find.text('Apple Watch'), findsNothing);
    expect(find.text('ファイル'), findsOneWidget);
    expect(find.text('Garmin'), findsOneWidget);
  });

  testWidgets('同期は直近 30 日、「さらに前」はその前の 30 日を読み込む', (tester) async {
    final garmin = _RecordingGarminService();
    await _open(tester, healthKit: false, garmin: garmin);
    await tester.tap(find.text('Garmin'));
    await tester.pumpAndSettle();
    expect(find.text('さらに前の 30 日を読み込む'), findsNothing);

    await tester.tap(find.text('データを同期'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstFrom = today.subtract(const Duration(days: 30));
    expect(garmin.calls.single, (from: firstFrom, to: today));
    expect(
        find.text('${formatListDate(firstFrom)} 以降を表示しています'), findsOneWidget);

    await tester.tap(find.text('さらに前の 30 日を読み込む'));
    await tester.pumpAndSettle();
    final secondTo = firstFrom.subtract(const Duration(days: 1));
    final secondFrom = secondTo.subtract(const Duration(days: 30));
    expect(garmin.calls.last, (from: secondFrom, to: secondTo));
    expect(
        find.text('${formatListDate(secondFrom)} 以降を表示しています'), findsOneWidget);
  });

  testWidgets('同期に失敗したら知らせる', (tester) async {
    await _open(tester, healthKit: false, garmin: _garmin());
    await tester.tap(find.text('Garmin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('データを同期'));
    await tester.pumpAndSettle();
    expect(
        find.text('Garmin のアクティビティを読み込めませんでした。もう一度お試しください。'), findsOneWidget);
  });

  group('インポート済みを隠す', () {
    final fresh = _activity('新しい散歩', DateTime(2026, 12, 20, 9));
    final imported = _activity('取り込んだ散歩', DateTime(2026, 12, 19, 9));

    testWidgets('初めは「インポート済み」として出し、チップを選ぶと隠す。選んだ状態は覚えておく', (tester) async {
      await _open(tester,
          healthKit: false,
          garmin: _ListGarminService([fresh, imported]),
          savedGroupIds: {imported.generateGroupId()});
      await _syncGarmin(tester);
      expect(find.text('インポート済みを隠す 1 件'), findsOneWidget);
      expect(find.text('新しい散歩（Garmin）'), findsOneWidget);
      expect(find.text('取り込んだ散歩（Garmin）'), findsOneWidget);
      expect(find.text('インポート済み'), findsOneWidget);

      await tester.tap(find.text('インポート済みを隠す 1 件'));
      await tester.pumpAndSettle();
      expect(find.text('新しい散歩（Garmin）'), findsOneWidget);
      expect(find.text('取り込んだ散歩（Garmin）'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('import_hide_imported'), isTrue);
    });

    testWidgets('前に「隠す」を選んでいれば、初めから隠す', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'coach_mark_import_shown': true, 'import_hide_imported': true});
      await _open(tester,
          healthKit: false,
          garmin: _ListGarminService([fresh, imported]),
          savedGroupIds: {imported.generateGroupId()});
      await _syncGarmin(tester);
      expect(find.text('取り込んだ散歩（Garmin）'), findsNothing);
    });

    testWidgets('隠していて全部インポート済みなら、隠していることを一言で知らせる', (tester) async {
      SharedPreferences.setMockInitialValues(
          {'coach_mark_import_shown': true, 'import_hide_imported': true});
      await _open(tester,
          healthKit: false,
          garmin: _ListGarminService([fresh, imported]),
          savedGroupIds: {fresh.generateGroupId(), imported.generateGroupId()});
      await _syncGarmin(tester);
      expect(
          find.text('新しいアクティビティはありません（インポート済みの 2 件を隠しています）'), findsOneWidget);
    });

    testWidgets('インポート済みが無ければ、チップを出さない', (tester) async {
      await _open(tester,
          healthKit: false, garmin: _ListGarminService([fresh, imported]));
      await _syncGarmin(tester);
      expect(find.textContaining('インポート済みを隠す'), findsNothing);
      expect(find.text('新しい散歩（Garmin）'), findsOneWidget);
      expect(find.text('取り込んだ散歩（Garmin）'), findsOneWidget);
    });
  });
}
