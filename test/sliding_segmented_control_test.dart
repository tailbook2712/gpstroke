import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/sliding_segmented_control.dart';

enum _Mode { free, route }

/// 選ばれた値を記録し、選択も反映する
Future<List<_Mode>> _pumpControl(WidgetTester tester,
    {_Mode initial = _Mode.free}) async {
  final calls = <_Mode>[];
  var selected = initial;
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: Center(
        child: StatefulBuilder(
          builder: (context, setState) => SlidingSegmentedControl<_Mode>(
            segments: const [
              SlidingSegment(value: _Mode.free, label: 'フリー'),
              SlidingSegment(value: _Mode.route, label: 'ルート'),
            ],
            selected: selected,
            onSelected: (mode) {
              calls.add(mode);
              setState(() => selected = mode);
            },
          ),
        ),
      ),
    ),
  ));
  return calls;
}

Alignment _thumbAlignment(WidgetTester tester) =>
    tester.widget<AnimatedAlign>(find.byType(AnimatedAlign)).alignment
        as Alignment;

void main() {
  testWidgets('押した選択肢を選び、選択中の背景がそこへスライドする', (tester) async {
    final calls = await _pumpControl(tester);
    expect(_thumbAlignment(tester), const Alignment(-1, 0));

    await tester.tap(find.text('ルート'));
    await tester.pumpAndSettle();
    expect(calls, [_Mode.route]);
    expect(_thumbAlignment(tester), const Alignment(1, 0));
  });

  testWidgets('選択中の選択肢をもう一度押しても知らせる（選び直しに使う）', (tester) async {
    final calls = await _pumpControl(tester, initial: _Mode.route);

    await tester.tap(find.text('ルート'));
    await tester.pumpAndSettle();
    expect(calls, [_Mode.route]);
  });

  testWidgets('指で左から右へスライドすると、右の選択肢を選ぶ', (tester) async {
    final calls = await _pumpControl(tester);

    await tester.drag(find.text('フリー'), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(calls, [_Mode.route]);
    expect(_thumbAlignment(tester), const Alignment(1, 0));
  });

  testWidgets('同じ選択肢の上でスライドを終えたときは、知らせない', (tester) async {
    final calls = await _pumpControl(tester);

    await tester.drag(find.text('フリー'), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(_thumbAlignment(tester), const Alignment(-1, 0));
  });
}
