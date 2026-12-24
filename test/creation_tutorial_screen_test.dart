import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/creation_tutorial.dart';
import 'package:walk_tracker_app/creation_tutorial_screen.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';

const _screen = Size(390, 760);

/// 一覧の画面からチュートリアルを開く（閉じたかを確かめるため）
Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = _screen;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => const CreationTutorialScreen()),
            ),
            child: const Text('開く'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
}

/// 画面と同じ計算で置いた雛形（キャンバスは AppBar と下のパネルを除いた領域）
TutorialStep _layout(WidgetTester tester, TutorialShape shape) {
  final canvas = tester.getRect(find.byType(DragTarget<int>));
  final area = Rect.fromLTRB(16, 128, canvas.width - 16, canvas.height - 16);
  return TutorialStep.layout(shape, area);
}

Offset _toGlobal(WidgetTester tester, Offset local) =>
    tester.getTopLeft(find.byType(DragTarget<int>)) + local;

/// 一覧の練習用の軌跡を、中心が [target]（画面の座標）に来るように置く
Future<void> _placeAt(WidgetTester tester, int index, Offset target) async {
  final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey('tutorial_stroke_tile_$index'))));
  await gesture.moveBy(const Offset(0, -30));
  await tester.pump();
  await gesture.moveTo(target);
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

/// 選んでいる軌跡（中心 [center]、画面の座標）を、回転ハンドルで [degrees] 度回す
Future<void> _rotate(WidgetTester tester, Offset center, double degrees) async {
  const radius = 50 * math.sqrt2;
  Offset at(double deg) {
    final a = deg * math.pi / 180;
    return center + Offset(radius * math.cos(a), radius * math.sin(a));
  }

  // ハンドルは枠の右上（-45 度）。引き始めの判定のぶんだけ動かしてから回す
  final gesture = await tester.startGesture(at(-45));
  await gesture.moveTo(at(-20));
  await tester.pump();
  for (var deg = -20.0; deg < -20 + degrees; deg += 10) {
    await gesture.moveTo(at(deg));
    await tester.pump();
  }
  await gesture.moveTo(at(-20 + degrees));
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

Finder _tile(int index) => find.byKey(ValueKey('tutorial_stroke_tile_$index'));

void main() {
  testWidgets('三角形から始まり、まず軌跡を置くよう案内する', (tester) async {
    await _open(tester);

    expect(find.text('作品の作り方'), findsOneWidget);
    expect(find.text('1 / 2　三角形'), findsOneWidget);
    expect(find.text(TutorialHint.place.message), findsOneWidget);
    // L 字と直線の 2 本を並べる（「練習用」の文字は出さない）
    expect(_tile(0), findsOneWidget);
    expect(_tile(1), findsOneWidget);
    expect(find.text('練習用'), findsNothing);
  });

  testWidgets('L 字と直線を置いて回し、点線に重ねると、できたと出て四角形に進む', (tester) async {
    await _open(tester);
    final step = _layout(tester, TutorialShape.triangle);

    // L 字は向きが違うので、回すよう案内する
    final cornerTarget = _toGlobal(tester, step.slotCenter(0));
    await _placeAt(tester, 0, cornerTarget);
    expect(_tile(0), findsNothing);
    expect(find.text(TutorialHint.rotate.message), findsOneWidget);

    // 90 度回すと左と下の辺に重なり、残りの直線を置くよう案内する
    await _rotate(tester, cornerTarget, 90);
    expect(find.text(TutorialHint.placeRest.message), findsOneWidget);

    // 直線は横向きなので、45 度回すと斜辺に重なる
    final lineTarget = _toGlobal(tester, step.slotCenter(1));
    await _placeAt(tester, 1, lineTarget);
    expect(find.text(TutorialHint.rotate.message), findsOneWidget);
    await _rotate(tester, lineTarget, 45);
    expect(find.text(TutorialHint.done.message), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.text('2 / 2　四角形'), findsOneWidget);
    // 四角形は L 字 2 本と直線 2 本
    for (var i = 0; i < 4; i++) {
      expect(_tile(i), findsOneWidget);
    }
  });

  testWidgets('置いた軌跡は、選んでからドラッグすると動く', (tester) async {
    await _open(tester);
    final step = _layout(tester, TutorialShape.triangle);
    final away = _toGlobal(tester, step.slotCenter(0) - const Offset(0, 120));

    // 離れた所に置いて、先に向きを合わせると、動かすよう案内する
    await _placeAt(tester, 0, away);
    expect(find.text(TutorialHint.rotate.message), findsOneWidget);
    await _rotate(tester, away, 90);
    expect(find.text(TutorialHint.move.message), findsOneWidget);

    // キャンバスの何も無い所をタップすると、選ぶのをやめる
    await tester.tapAt(_toGlobal(tester, const Offset(30, 400)));
    await tester.pump();
    expect(find.text(TutorialHint.select.message), findsOneWidget);

    // 選んでいない軌跡はドラッグしても動かない
    await tester.dragFrom(away, const Offset(0, 120));
    await tester.pump();
    expect(find.text(TutorialHint.select.message), findsOneWidget);

    // 選んでからドラッグすると動き、点線に重なると、残りを置くよう案内する
    await tester.tapAt(away);
    await tester.pump();
    expect(find.text(TutorialHint.move.message), findsOneWidget);
    final gesture = await tester.startGesture(away);
    for (var i = 1; i <= 6; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(find.text(TutorialHint.placeRest.message), findsOneWidget);
  });

  testWidgets('「次へ」で進み、最後は「自分の軌跡で作ってみよう」で閉じる', (tester) async {
    await _open(tester);

    await tester.tap(find.text('次へ'));
    await tester.pump();
    expect(find.text('2 / 2　四角形'), findsOneWidget);

    await tester.tap(find.text('次へ'));
    await tester.pump();
    expect(find.text('作品の作り方は以上です'), findsOneWidget);
    expect(find.text('次へ'), findsNothing);
    expect(find.text('すべての軌跡を置きました'), findsOneWidget);

    await tester.tap(find.text('自分の軌跡で作ってみよう'));
    await tester.pumpAndSettle();
    expect(find.byType(CreationTutorialScreen), findsNothing);
  });

  testWidgets('左上の × でいつでも閉じられる', (tester) async {
    await _open(tester);

    await tester.tap(find.byTooltip('チュートリアルを終える'));
    await tester.pumpAndSettle();
    expect(find.byType(CreationTutorialScreen), findsNothing);
  });
}
