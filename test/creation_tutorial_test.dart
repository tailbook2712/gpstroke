import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/creation_tutorial.dart';

const _area = Rect.fromLTRB(16, 128, 374, 600);

/// 一覧の [index] 番目の練習用の軌跡を、[position] に [rotation] で置いたもの
TutorialStroke _stroke(TutorialStep step,
        {int index = 0, required Offset position, double rotation = 0}) =>
    step.strokeAt(index, position)..rotation = rotation;

void _expectClose(Offset actual, Offset expected) {
  expect(actual.dx, closeTo(expected.dx, 1e-6));
  expect(actual.dy, closeTo(expected.dy, 1e-6));
}

void main() {
  group('TutorialSegment', () {
    test('点から線分までの距離（線分の外では近い端までの距離）', () {
      const segment = TutorialSegment(Offset(0, 0), Offset(100, 0));
      expect(segment.distanceTo(const Offset(50, 10)), closeTo(10, 1e-9));
      expect(segment.distanceTo(const Offset(-30, 40)), closeTo(50, 1e-9));
      expect(segment.distanceTo(const Offset(130, 0)), closeTo(30, 1e-9));
    });
  });

  group('TutorialStroke', () {
    test('形を中心のまわりに回して、中心の位置に置く', () {
      final stroke = TutorialStroke(
        shape: const [Offset(-50, 0), Offset(50, 0)],
        position: const Offset(200, 200),
        rotation: math.pi / 2,
      );
      _expectClose(stroke.points[0], const Offset(200, 150));
      _expectClose(stroke.points[1], const Offset(200, 250));
    });

    test('点から軌跡までの距離は、いちばん近い線分までの距離', () {
      final stroke = TutorialStroke(
        shape: const [Offset(-50, -50), Offset(-50, 50), Offset(50, 50)],
        position: Offset.zero,
      );
      expect(stroke.distanceTo(const Offset(-40, 0)), closeTo(10, 1e-9));
      expect(stroke.distanceTo(const Offset(0, 60)), closeTo(10, 1e-9));
    });

    test('形を囲む正方形の一辺', () {
      expect(
          tutorialShapeSide(
              const [Offset(-50, -30), Offset(40, 50), Offset(10, 0)]),
          100);
    });
  });

  group('tutorialWobble', () {
    const keyPoints = [Offset(0, 0), Offset(0, 200), Offset(200, 200)];

    test('両端と角はそのまま残し、そのあいだに点を足す', () {
      final path = tutorialWobble(keyPoints, seed: 1);
      expect(path.first, keyPoints[0]);
      expect(path.last, keyPoints[2]);
      expect(path, contains(keyPoints[1]));
      expect(path.length, greaterThan(20));
    });

    test('揺れは小さく、辺から 6 より離れない', () {
      final path = tutorialWobble(keyPoints, seed: 1);
      for (final p in path) {
        final distance = math.min(
            const TutorialSegment(Offset(0, 0), Offset(0, 200)).distanceTo(p),
            const TutorialSegment(Offset(0, 200), Offset(200, 200))
                .distanceTo(p));
        expect(distance, lessThanOrEqualTo(6.0 * 1.2 + 1e-9));
      }
      // まっすぐではない
      expect(path.any((p) => p.dx.abs() > 0.5 && p.dy < 190), isTrue);
    });

    test('同じ seed なら同じ揺れ、違う seed なら違う揺れ', () {
      expect(tutorialWobble(keyPoints, seed: 3),
          tutorialWobble(keyPoints, seed: 3));
      expect(tutorialWobble(keyPoints, seed: 3),
          isNot(tutorialWobble(keyPoints, seed: 4)));
    });
  });

  group('TutorialStep.layout', () {
    test('三角形は直角二等辺三角形で、辺は 3 本。L 字と直線の 2 本で作る', () {
      final step = TutorialStep.layout(TutorialShape.triangle, _area);
      expect(step.edges, hasLength(3));
      expect(step.slots.map((slot) => slot.length), [3, 2]);
      expect(step.strokeShapes.map((shape) => shape.length), [3, 2]);
      expect(step.strokePaths, hasLength(2));
      // 斜辺は脚の √2 倍
      final legs = step.edges.map((e) => e.length).toList()..sort();
      expect(legs[0], closeTo(legs[1], 1e-6));
      expect(legs[2], closeTo(legs[0] * math.sqrt2, 1e-6));
    });

    test('四角形は辺が 4 本。短い辺のある L 字 2 本と、直線 2 本で作る', () {
      final step = TutorialStep.layout(TutorialShape.square, _area);
      expect(step.edges, hasLength(4));
      for (final edge in step.edges) {
        expect(edge.length, closeTo(step.edgeLength, 1e-6));
      }
      expect(step.slots.map((slot) => slot.length), [3, 3, 2, 2]);

      double segment(List<Offset> points, int i) =>
          (points[i + 1] - points[i]).distance;
      final side = step.edgeLength;
      // L 字は長い辺が 1 辺ぶんで、短い辺の長さは 2 本で違う
      for (final l in step.slots.take(2)) {
        expect(segment(l, 0), closeTo(side, 1e-6));
        expect(segment(l, 1), lessThan(side / 2));
      }
      expect(segment(step.slots[0], 1),
          isNot(closeTo(segment(step.slots[1], 1), 1)));
      // 直線の長さも 2 本で違い、L 字の短い辺と足すと 1 辺になる
      expect(segment(step.slots[0], 1) + segment(step.slots[2], 0),
          closeTo(side, 1e-6));
      expect(segment(step.slots[1], 1) + segment(step.slots[3], 0),
          closeTo(side, 1e-6));
      expect(segment(step.slots[2], 0),
          isNot(closeTo(segment(step.slots[3], 0), 1)));
    });

    test('練習用の軌跡は、軌跡のように揺らして描く（2 本の揺れは違う）', () {
      final step = TutorialStep.layout(TutorialShape.square, _area);
      expect(step.strokePaths[0].length, greaterThan(3));
      expect(step.strokePaths[0], isNot(step.strokePaths[1]));
      final stroke = step.strokeAt(0, const Offset(100, 100));
      expect(stroke.drawnPoints.length, step.strokePaths[0].length);
      expect(stroke.points.length, 3);
    });

    test('雛形は案内のカードに隠れない範囲に収まる', () {
      for (final shape in TutorialShape.values) {
        final step = TutorialStep.layout(shape, _area);
        for (final edge in step.edges) {
          for (final point in [edge.start, edge.end]) {
            expect(_area.inflate(1e-6).contains(point), isTrue,
                reason: '${shape.label} $point');
          }
        }
      }
    });

    test('練習用の軌跡を置く所の中心に置き、決まった角度だけ回すと重なる', () {
      // 三角形：L 字は 90 度、直線は 45 度。四角形：L 字と直線の 1 本ずつを 90 度
      final rotations = {
        TutorialShape.triangle: [math.pi / 2, math.pi / 4],
        TutorialShape.square: [math.pi / 2, 0.0, math.pi / 2, 0.0],
      };
      for (final entry in rotations.entries) {
        final step = TutorialStep.layout(entry.key, _area);
        for (var i = 0; i < entry.value.length; i++) {
          final placed = _stroke(step, index: i, position: step.slotCenter(i));
          if (entry.value[i] != 0) {
            // 回す前は、その置く所には重ならない
            expect(fittedSlots([placed], step).containsKey(i), isFalse,
                reason: '${entry.key.label} $i');
          }
          placed.rotation = entry.value[i];
          expect(fittedSlots([placed], step), {i: 0},
              reason: '${entry.key.label} $i');
        }
      }
    });
  });

  group('strokeFitsSlot', () {
    const slot = [Offset(100, 100), Offset(100, 300), Offset(300, 300)];

    test('同じ形で、どの点も置く所の点の近くにあれば重なっている（逆の順でもよい）', () {
      expect(
          strokeFitsSlot(const [
            Offset(108, 94),
            Offset(108, 294),
            Offset(308, 294),
          ], slot, 24),
          isTrue);
      expect(strokeFitsSlot(slot.reversed.toList(), slot, 24), isTrue);
    });

    test('角でも端でも、1 点でも離れていれば重なっていない', () {
      expect(
          strokeFitsSlot(const [
            Offset(100, 100),
            Offset(130, 300),
            Offset(300, 300),
          ], slot, 24),
          isFalse);
    });

    test('点が近くても、辺の長さの違う形は重ならない', () {
      // どちらの辺も 15 短い L 字（両端と角のずれは上限の 24 以内、長さの差は 12 を超える）
      expect(
          strokeFitsSlot(const [
            Offset(100, 115),
            Offset(100, 300),
            Offset(285, 300),
          ], slot, 24),
          isFalse);
    });

    test('点の数が違えば重ならない', () {
      expect(
          strokeFitsSlot(const [Offset(100, 100), Offset(300, 300)], slot, 24),
          isFalse);
    });

    test('ずれの上限は辺の長さの 12%（20 より小さくしない）', () {
      expect(tutorialFitTolerance(200), closeTo(24, 1e-9));
      expect(tutorialFitTolerance(50), 20);
    });
  });

  group('tutorialHintFor', () {
    final triangle = TutorialStep.layout(TutorialShape.triangle, _area);
    final square = TutorialStep.layout(TutorialShape.square, _area);
    final target = triangle.slotCenter(0);

    TutorialHint hint(List<TutorialStroke> strokes,
            {int? selected, int remaining = 0, TutorialStep? step}) =>
        tutorialHintFor(
          strokes: strokes,
          step: step ?? triangle,
          selected: selected,
          remaining: remaining,
        );

    test('まだ置いていなければ、置く', () {
      expect(hint([], remaining: 2), TutorialHint.place);
    });

    test('置いた軌跡を選んでいなければ、選ぶ', () {
      expect(hint([_stroke(triangle, position: target)], remaining: 1),
          TutorialHint.select);
    });

    test('向きが違えば、場所にかかわらず回す', () {
      expect(
          hint([_stroke(triangle, position: target)],
              selected: 0, remaining: 1),
          TutorialHint.rotate);
      expect(
          hint([_stroke(triangle, position: target - const Offset(0, 150))],
              selected: 0, remaining: 1),
          TutorialHint.rotate);
    });

    test('向きが合っていて場所が違えば、動かす', () {
      expect(
          hint([
            _stroke(triangle,
                position: target - const Offset(0, 150), rotation: math.pi / 2)
          ], selected: 0, remaining: 1),
          TutorialHint.move);
    });

    test('1 本目が重なり、一覧に残りがあれば、残りも置く', () {
      expect(
          hint([_stroke(triangle, position: target, rotation: math.pi / 2)],
              selected: 0, remaining: 1),
          TutorialHint.placeRest);
    });

    test('2 本とも重なれば、できた', () {
      expect(
          hint([
            _stroke(triangle, position: target, rotation: math.pi / 2),
            _stroke(triangle,
                index: 1,
                position: triangle.slotCenter(1),
                rotation: math.pi / 4),
          ], selected: 1),
          TutorialHint.done);
    });

    test('四角形で、長さの違う直線の置く所には合わせない', () {
      // 左の辺の残り（短い直線）を、縦向きのまま右の辺の残りの所に置いても重ならない
      final shortLine =
          _stroke(square, index: 3, position: square.slotCenter(2));
      expect(fittedSlots([shortLine], square), isEmpty);
      // 向きは左の辺の残りと合っているので、動かすよう案内する
      expect(hint([shortLine], selected: 0, remaining: 3, step: square),
          TutorialHint.move);
    });
  });
}
