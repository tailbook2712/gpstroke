import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walk_tracker_app/garmin_import_screen.dart';
import 'package:walk_tracker_app/healthkit_service.dart';
import 'package:walk_tracker_app/tcx_parser.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/utils/display_format.dart';

/// 接続済みのヘルスケアの代わり。頼まれた期間を覚えておき、
/// 読み込むたびに [responses] を前から 1 つずつ返す（尽きたら空）
class _FakeHealthKitService extends HealthKitService {
  _FakeHealthKitService([this.responses = const []]);

  final List<List<SmartwatchWorkout>> responses;
  final List<({DateTime from, DateTime to})> calls = [];

  /// true にすると、次の読み込みを失敗させる
  bool failNext = false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isConnected() async => true;

  @override
  Future<bool> hasShownConnectPrompt() async => true;

  @override
  Future<List<SmartwatchWorkout>> fetchWorkouts({
    required double userHeightCm,
    required DateTime from,
    required DateTime to,
  }) async {
    if (failNext) {
      failNext = false;
      throw Exception('HealthKit エラー');
    }
    calls.add((from: from, to: to));
    return calls.length <= responses.length ? responses[calls.length - 1] : [];
  }
}

SmartwatchWorkout _workout(String name, DateTime recordDate) =>
    SmartwatchWorkout(
      uuid: name,
      sourceName: 'ワークアウト',
      activity: GarminActivityData(
        activityName: name,
        positions: const [],
        recordDate: recordDate,
        distance: 1.2,
        steps: 1500,
      ),
    );

Future<void> _open(WidgetTester tester, HealthKitService service) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: GarminImportScreen(
      healthKitService: service,
      isTrajectorySaved: (_) async => false,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  // コーチマークは見たことにして、画面だけを見る
  setUp(() => SharedPreferences.setMockInitialValues(
      {'coach_mark_import_shown': true}));

  testWidgets('同期は直近 30 日、「さらに前」はその前の 30 日を読み込む', (tester) async {
    final healthKit = _FakeHealthKitService();
    await _open(tester, healthKit);
    expect(find.text('さらに前の 30 日を読み込む'), findsNothing);

    await _tap(tester, 'データを同期');
    final firstFrom = _today().subtract(const Duration(days: 30));
    expect(healthKit.calls.single, (from: firstFrom, to: _today()));
    expect(
        find.text('${formatListDate(firstFrom)} 以降を表示しています'), findsOneWidget);

    await _tap(tester, 'さらに前の 30 日を読み込む');
    final secondTo = firstFrom.subtract(const Duration(days: 1));
    final secondFrom = secondTo.subtract(const Duration(days: 30));
    expect(healthKit.calls.last, (from: secondFrom, to: secondTo));
    expect(
        find.text('${formatListDate(secondFrom)} 以降を表示しています'), findsOneWidget);
  });

  testWidgets('直近 30 日に見つからなくても、「さらに前」を読み込める', (tester) async {
    final older = _workout('先月の散歩', DateTime(2026, 11, 10, 9));
    await _open(
        tester,
        _FakeHealthKitService([
          [],
          [older],
        ]));

    await _tap(tester, 'データを同期');
    expect(find.textContaining('ルート付きのワークアウトが見つかりませんでした'), findsOneWidget);

    await _tap(tester, 'さらに前の 30 日を読み込む');
    expect(find.textContaining('ルート付きのワークアウトが見つかりませんでした'), findsNothing);
    expect(find.text('先月の散歩（ワークアウト）'), findsOneWidget);
  });

  testWidgets('「さらに前」の分は一覧の後ろに足し、重なったものは 1 つにまとめる', (tester) async {
    final recent = _workout('今月の散歩', DateTime(2026, 12, 20, 9));
    final older = _workout('先月の散歩', DateTime(2026, 11, 10, 9));
    await _open(
        tester,
        _FakeHealthKitService([
          [recent],
          [recent, older],
        ]));

    await _tap(tester, 'データを同期');
    await _tap(tester, 'さらに前の 30 日を読み込む');
    final recentTile = find.text('今月の散歩（ワークアウト）');
    final olderTile = find.text('先月の散歩（ワークアウト）');
    expect(recentTile, findsOneWidget);
    expect(olderTile, findsOneWidget);
    // 新しい順
    expect(tester.getTopLeft(recentTile).dy,
        lessThan(tester.getTopLeft(olderTile).dy));
  });

  testWidgets('同期し直すと、さかのぼった分は捨てて直近 30 日に戻る', (tester) async {
    final recent = _workout('今月の散歩', DateTime(2026, 12, 20, 9));
    final older = _workout('先月の散歩', DateTime(2026, 11, 10, 9));
    final healthKit = _FakeHealthKitService([
      [recent],
      [older],
      [recent],
    ]);
    await _open(tester, healthKit);

    await _tap(tester, 'データを同期');
    await _tap(tester, 'さらに前の 30 日を読み込む');
    expect(find.text('先月の散歩（ワークアウト）'), findsOneWidget);

    await _tap(tester, 'データを同期');
    expect(find.text('今月の散歩（ワークアウト）'), findsOneWidget);
    expect(find.text('先月の散歩（ワークアウト）'), findsNothing);
    final from = _today().subtract(const Duration(days: 30));
    expect(healthKit.calls.last, (from: from, to: _today()));
    expect(find.text('${formatListDate(from)} 以降を表示しています'), findsOneWidget);
  });

  testWidgets('「さらに前」に失敗したら知らせ、読み込んだ一覧と期間はそのまま', (tester) async {
    final recent = _workout('今月の散歩', DateTime(2026, 12, 20, 9));
    final healthKit = _FakeHealthKitService([
      [recent],
    ]);
    await _open(tester, healthKit);

    await _tap(tester, 'データを同期');
    healthKit.failNext = true;
    await _tap(tester, 'さらに前の 30 日を読み込む');
    expect(find.text('ワークアウトを読み込めませんでした。もう一度お試しください。'), findsOneWidget);
    expect(find.text('今月の散歩（ワークアウト）'), findsOneWidget);
    final from = _today().subtract(const Duration(days: 30));
    expect(find.text('${formatListDate(from)} 以降を表示しています'), findsOneWidget);
  });
}
