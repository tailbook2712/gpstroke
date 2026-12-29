import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:walk_tracker_app/garmin_import_screen.dart';
import 'package:walk_tracker_app/healthkit_service.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';

/// ヘルスケアの代わり（使えるかどうかと、接続を尋ねたかだけを持つ）
class _FakeHealthKitService extends HealthKitService {
  _FakeHealthKitService({required this.available});

  final bool available;
  bool promptShown = false;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> isConnected() async => false;

  @override
  Future<bool> hasShownConnectPrompt() async => promptShown;

  @override
  Future<void> markConnectPromptShown() async => promptShown = true;
}

const _coachMarkShownKey = 'coach_mark_import_shown';
const _connectPromptTitle = 'ヘルスケアと接続しますか？';

/// コーチマークの光は動き続けるため、pumpAndSettle ではなく一定の時間だけ進める
/// （次へ進むときは、光を消す動きと次の光を出す動きで 2 秒近くかかる）
Future<void> _pumpFor(WidgetTester tester, {int ms = 3000}) async {
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openScreen(WidgetTester tester, HealthKitService service) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: GarminImportScreen(healthKitService: service),
  ));
  await _pumpFor(tester);
}

/// コーチマークの暗い所をタップして、次へ進める
Future<void> _tapOverlay(WidgetTester tester) async {
  await tester.tapAt(const Offset(400, 300));
  await _pumpFor(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('ヘルスケアが使えない端末では、ファイルを選ぶボタンだけを案内し、2回目は出さない',
      (tester) async {
    await _openScreen(tester, _FakeHealthKitService(available: false));

    expect(find.text('ファイルから軌跡を作る'), findsOneWidget);
    expect(find.text('インポートの方法'), findsNothing);

    await tester.tap(find.text('スキップ'));
    await _pumpFor(tester);
    expect(find.text('ファイルから軌跡を作る'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_coachMarkShownKey), isTrue);

    // 開き直しても出ない
    await tester.pumpWidget(const SizedBox.shrink());
    await _openScreen(tester, _FakeHealthKitService(available: false));
    expect(find.text('ファイルから軌跡を作る'), findsNothing);
  });

  testWidgets('ヘルスケアが使える端末では、タブとヘルスケアのボタンを案内してから、接続するかを尋ねる',
      (tester) async {
    final service = _FakeHealthKitService(available: true);
    await _openScreen(tester, service);

    // 1つ目：タブ。接続するかはまだ尋ねない
    expect(find.text('インポートの方法'), findsOneWidget);
    expect(find.text(_connectPromptTitle), findsNothing);
    expect(service.promptShown, isFalse);

    // 2つ目：ヘルスケアと接続のボタン
    await _tapOverlay(tester);
    expect(find.text('直近 30 日のルート付きのワークアウトから、保存するものを選べます'),
        findsOneWidget);
    expect(find.text(_connectPromptTitle), findsNothing);

    // 閉じたら、接続するかを尋ねる
    await _tapOverlay(tester);
    expect(find.text('インポートの方法'), findsNothing);
    expect(find.text(_connectPromptTitle), findsOneWidget);
    expect(service.promptShown, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_coachMarkShownKey), isTrue);
  });

  testWidgets('コーチマークを見たことがあれば、すぐに接続するかを尋ねる', (tester) async {
    SharedPreferences.setMockInitialValues({_coachMarkShownKey: true});
    await _openScreen(tester, _FakeHealthKitService(available: true));

    expect(find.text('インポートの方法'), findsNothing);
    expect(find.text(_connectPromptTitle), findsOneWidget);
  });
}
