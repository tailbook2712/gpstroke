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

Future<void> _open(WidgetTester tester,
    {required bool healthKit, GarminPersonalService? garmin}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: GarminImportScreen(
      healthKitService: _FakeHealthKitService(available: healthKit),
      garminPersonalService: garmin,
    ),
  ));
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

  testWidgets('Garmin を渡すと、短い名前の 3 つのタブになり、Garmin のタブで同期できる',
      (tester) async {
    await _open(tester, healthKit: true, garmin: _garmin());
    expect(find.text('Apple Watch'), findsOneWidget);
    expect(find.text('ファイル'), findsOneWidget);
    expect(find.text('Garmin'), findsOneWidget);

    await tester.tap(find.text('Garmin'));
    await tester.pumpAndSettle();
    expect(find.text('Garmin と同期'), findsOneWidget);
    expect(find.text('「データを同期」を押してください'), findsOneWidget);
  });

  testWidgets('ヘルスケアが使えない端末でも、Garmin を渡せばファイルと Garmin のタブになる',
      (tester) async {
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
    expect(find.text('${formatListDate(firstFrom)} 以降を表示しています'),
        findsOneWidget);

    await tester.tap(find.text('さらに前の 30 日を読み込む'));
    await tester.pumpAndSettle();
    final secondTo = firstFrom.subtract(const Duration(days: 1));
    final secondFrom = secondTo.subtract(const Duration(days: 30));
    expect(garmin.calls.last, (from: secondFrom, to: secondTo));
    expect(find.text('${formatListDate(secondFrom)} 以降を表示しています'),
        findsOneWidget);
  });

  testWidgets('同期に失敗したら知らせる', (tester) async {
    await _open(tester, healthKit: false, garmin: _garmin());
    await tester.tap(find.text('Garmin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('データを同期'));
    await tester.pumpAndSettle();
    expect(find.text('Garmin のアクティビティを読み込めませんでした。もう一度お試しください。'),
        findsOneWidget);
  });
}
