import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/widgets/upward_draggable.dart';

/// 横に流れる一覧に部品を並べ、上に置く先（DragTarget）を置いた画面
Future<
    ({
      ScrollController scroll,
      List<int> dropped,
      List<int> tapped,
      List<int> started,
      List<int> canceled,
    })> _pumpList(WidgetTester tester) async {
  final scroll = ScrollController();
  final dropped = <int>[];
  final tapped = <int>[];
  final started = <int>[];
  final canceled = <int>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          Expanded(
            child: DragTarget<int>(
              onAcceptWithDetails: (details) => dropped.add(details.data),
              builder: (context, candidates, rejected) =>
                  const SizedBox.expand(key: Key('target')),
            ),
          ),
          SizedBox(
            height: 100,
            child: ListView.builder(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              itemCount: 20,
              itemBuilder: (context, index) => UpwardDraggable<int>(
                data: index,
                feedback: Text('feedback $index'),
                onTap: () => tapped.add(index),
                onDragStarted: () => started.add(index),
                onDragCanceled: () => canceled.add(index),
                child: SizedBox(
                  width: 80,
                  child: Center(child: Text('tile $index')),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ));
  addTearDown(scroll.dispose);
  return (
    scroll: scroll,
    dropped: dropped,
    tapped: tapped,
    started: started,
    canceled: canceled,
  );
}

/// iPhone（スクロールが跳ね返る）と Android の両方で確かめる
const _platforms =
    TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android});

void main() {
  testWidgets('上へ引くと、長押ししなくてもすぐドラッグが始まり、上に置ける', (tester) async {
    final list = await _pumpList(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('tile 1')));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.text('feedback 1'), findsOneWidget);

    await gesture.moveTo(tester.getCenter(find.byKey(const Key('target'))));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(list.dropped, [1]);
    expect(list.scroll.offset, 0);
  }, variant: _platforms);

  testWidgets('横に引くと一覧が流れ、ドラッグは始まらない', (tester) async {
    final list = await _pumpList(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('tile 1')));
    // 1 回で大きく動かすと、その分はすべてスクロールを始める判定に使われるため、
    // 指を少しずつ動かす
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump();
    }
    expect(find.textContaining('feedback'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(list.scroll.offset, greaterThan(0));
    expect(list.dropped, isEmpty);
  }, variant: _platforms);

  testWidgets('長押ししてから上へ引いても置ける', (tester) async {
    final list = await _pumpList(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('tile 2')));
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('target'))));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(list.dropped, [2]);
    expect(list.tapped, isEmpty);
  }, variant: _platforms);

  testWidgets('タップすると onTap が呼ばれ、ドラッグは始まらない', (tester) async {
    final list = await _pumpList(tester);

    await tester.tap(find.text('tile 3'));
    await tester.pump();

    expect(list.tapped, [3]);
    expect(list.dropped, isEmpty);
  }, variant: _platforms);

  testWidgets('引き始めに軽く振動させる', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await _pumpList(tester);

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('tile 1')));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(haptics, ['HapticFeedbackType.selectionClick']);
  }, variant: _platforms);

  testWidgets('引き始めたときと、置く先の無いところで離したときに知らせる', (tester) async {
    final list = await _pumpList(tester);

    // 置く先に置いたときは、引き始めだけを知らせる
    var gesture =
        await tester.startGesture(tester.getCenter(find.text('tile 1')));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('target'))));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(list.started, [1]);
    expect(list.canceled, isEmpty);

    // 一覧の上（置く先の無いところ）に戻して離す
    gesture = await tester.startGesture(tester.getCenter(find.text('tile 2')));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(list.started, [1, 2]);
    expect(list.canceled, [2]);
    expect(list.dropped, [1]);
  });
}
