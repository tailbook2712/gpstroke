import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/utils/trajectory_sort.dart';
import 'package:walk_tracker_app/widgets/trajectory_sort_chip.dart';

/// 選ばれた並び順を記録する
Future<List<TrajectorySortOrder>> _pumpChip(
  WidgetTester tester, {
  TrajectorySortOrder order = TrajectorySortOrder.newest,
  bool isLocating = false,
}) async {
  final calls = <TrajectorySortOrder>[];
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Center(
        child: TrajectorySortChip(
          order: order,
          isLocating: isLocating,
          onSelected: calls.add,
        ),
      ),
    ),
  ));
  return calls;
}

void main() {
  testWidgets('選んでいる並び順を出し、高さは Material 3 のチップと同じ 32', (tester) async {
    await _pumpChip(tester, order: TrajectorySortOrder.longest);

    expect(find.text('長い順'), findsOneWidget);
    expect(tester.getSize(find.byType(ActionChip)).height,
        TrajectorySortChip.height);
  });

  testWidgets('押すと 5 つの並び順のメニューが開き、選んでいるものに印が付く', (tester) async {
    await _pumpChip(tester, order: TrajectorySortOrder.oldest);

    await tester.tap(find.byType(ActionChip));
    await tester.pumpAndSettle();

    for (final order in TrajectorySortOrder.values) {
      expect(
          find.widgetWithText(MenuItemButton, order.menuLabel), findsOneWidget);
    }
    final checked = find.ancestor(
        of: find.byIcon(Icons.check_rounded),
        matching: find.byType(MenuItemButton));
    expect(checked, findsOneWidget);
    expect(find.descendant(of: checked, matching: find.text('古い順')),
        findsOneWidget);
  });

  testWidgets('メニューで選んだ並び順を知らせ、メニューを閉じる', (tester) async {
    final calls = await _pumpChip(tester);

    await tester.tap(find.byType(ActionChip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('現在地から近い順'));
    await tester.pumpAndSettle();

    expect(calls, [TrajectorySortOrder.nearest]);
    expect(find.byType(MenuItemButton), findsNothing);
  });

  testWidgets('現在地を取得している間は、読み込み中を出し、押してもメニューが開かない', (tester) async {
    await _pumpChip(tester,
        order: TrajectorySortOrder.nearest, isLocating: true);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.sort_rounded), findsNothing);

    await tester.tap(find.byType(ActionChip), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(MenuItemButton), findsNothing);
  });
}
