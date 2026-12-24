import 'dart:math' as math;
import 'dart:ui';

/// 作品制作のチュートリアル（#189）の、雛形の図形・練習用の軌跡・できたかの判定
///
/// 雛形の辺をすべて点線で描き、練習用の軌跡（L 字と直線）を自分で置いて、回して、
/// 動かして点線に重ね、何本かを組み合わせて形を作る。
/// 練習用の軌跡は、歩いた軌跡のように少し揺らして描く（できたかの判定は、揺らす前の
/// 両端と角で行う）。歩いた記録ではなく、チュートリアルの中だけで使う
/// （軌跡の一覧・作品・下書きには入れない）

/// 線分
class TutorialSegment {
  const TutorialSegment(this.start, this.end);

  final Offset start;
  final Offset end;

  double get length => (end - start).distance;

  /// 点から線分までの距離
  double distanceTo(Offset point) {
    final d = end - start;
    final lengthSquared = d.dx * d.dx + d.dy * d.dy;
    if (lengthSquared == 0) return (point - start).distance;
    final t = (((point - start).dx * d.dx + (point - start).dy * d.dy) /
            lengthSquared)
        .clamp(0.0, 1.0);
    return (point - (start + d * t)).distance;
  }
}

Offset _rotate(Offset point, double angle) {
  final c = math.cos(angle);
  final s = math.sin(angle);
  return Offset(point.dx * c - point.dy * s, point.dx * s + point.dy * c);
}

/// 点の並びを囲む長方形の中心
Offset _boundsCenter(List<Offset> points) {
  final xs = points.map((p) => p.dx);
  final ys = points.map((p) => p.dy);
  return Offset((xs.reduce(math.min) + xs.reduce(math.max)) / 2,
      (ys.reduce(math.min) + ys.reduce(math.max)) / 2);
}

/// 形（中心を原点にした点の並び）を囲む、中心をそろえた正方形の一辺
double tutorialShapeSide(List<Offset> shape) =>
    2 * shape.map((p) => math.max(p.dx.abs(), p.dy.abs())).reduce(math.max);

/// 両端と角をたどる線を、歩いた軌跡のように少し揺らす（[seed] ごとに決まった揺れ）
///
/// 辺ごとに細かく点を打ち、辺に直角の向きにゆるやかな揺れと小さなぶれを足す。
/// 両端と角では揺らさないので、元の点はそのまま残る
List<Offset> tutorialWobble(List<Offset> keyPoints, {required int seed}) {
  final random = math.Random(seed);
  final result = <Offset>[keyPoints.first];
  for (var i = 0; i + 1 < keyPoints.length; i++) {
    final from = keyPoints[i];
    final to = keyPoints[i + 1];
    final length = (to - from).distance;
    if (length == 0) continue;
    final normal = Offset(-(to - from).dy, (to - from).dx) / length;
    final amplitude = math.min(6.0, length * 0.02);
    final phase1 = random.nextDouble() * 2 * math.pi;
    final phase2 = random.nextDouble() * 2 * math.pi;
    final count = math.max(6, (length / 8).round());
    for (var k = 1; k < count; k++) {
      final t = k / count;
      final wave = 0.65 * math.sin(2 * math.pi * 1.3 * t + phase1) +
          0.35 * math.sin(2 * math.pi * 3.1 * t + phase2);
      final jitter = (random.nextDouble() - 0.5) * 0.4;
      // 両端に近いほど揺れを小さくする
      final offset = amplitude * (wave + jitter) * math.sin(math.pi * t);
      result.add(Offset.lerp(from, to, t)! + normal * offset);
    }
    result.add(to);
  }
  return result;
}

/// キャンバスに置いた練習用の軌跡
class TutorialStroke {
  TutorialStroke({
    required this.shape,
    List<Offset>? path,
    required this.position,
    this.rotation = 0.0,
  }) : path = path ?? shape;

  /// 回す前の形（中心を原点にした両端と角。直線なら 2 点、L 字なら 3 点）。
  /// できたかの判定に使う
  final List<Offset> shape;

  /// 回す前の、描く線（[shape] を軌跡のように揺らした点の並び。座標は [shape] と同じ）
  final List<Offset> path;

  /// 中心（回す中心でもある。キャンバスの座標）
  Offset position;

  /// 回した角度（ラジアン）
  double rotation;

  /// キャンバスの上の点の並び
  List<Offset> get points => pointsAt(position);

  /// 中心を [center] に置いたときの、キャンバスの上の点の並び（今の向きのまま）
  List<Offset> pointsAt(Offset center) =>
      [for (final p in shape) center + _rotate(p, rotation)];

  /// キャンバスの上の、描く線
  List<Offset> get drawnPoints =>
      [for (final p in path) position + _rotate(p, rotation)];

  /// 点から軌跡までの距離
  double distanceTo(Offset point) {
    final p = points;
    var nearest = double.infinity;
    for (var i = 0; i + 1 < p.length; i++) {
      nearest =
          math.min(nearest, TutorialSegment(p[i], p[i + 1]).distanceTo(point));
    }
    return nearest;
  }
}

/// 雛形の図形
enum TutorialShape {
  triangle('三角形'),
  square('四角形');

  const TutorialShape(this.label);
  final String label;
}

/// チュートリアルの 1 つの手順（1 つの雛形）
class TutorialStep {
  const TutorialStep({
    required this.shape,
    required this.edges,
    required this.slots,
    required this.strokeShapes,
    required this.strokePaths,
  });

  final TutorialShape shape;

  /// 雛形のすべての辺（点線で描く）
  final List<TutorialSegment> edges;

  /// 軌跡を置く所（雛形の辺をたどる、両端と角の並び）
  final List<List<Offset>> slots;

  /// 一覧に並べる練習用の軌跡の、回す前の形（[slots] と同じ順。中心を原点にした両端と角）
  final List<List<Offset>> strokeShapes;

  /// 一覧に並べる練習用の軌跡の、描く線（[strokeShapes] を軌跡のように揺らしたもの）
  final List<List<Offset>> strokePaths;

  /// 一覧の [index] 番目の練習用の軌跡を、[position] に置いたもの
  TutorialStroke strokeAt(int index, Offset position) => TutorialStroke(
        shape: strokeShapes[index],
        path: strokePaths[index],
        position: position,
      );

  /// 軌跡を置く所の中心（練習用の軌跡の中心をここに置き、向きを合わせると重なる）
  Offset slotCenter(int index) => _boundsCenter(slots[index]);

  /// 雛形の辺の長さ（判定の甘さの基準）
  double get edgeLength => edges.map((e) => e.length).reduce(math.min);

  /// [area]（キャンバスのうち、案内のカードに隠れない所）の中央に雛形を置く
  ///
  /// - 三角形（直角二等辺三角形）：左と下の辺に L 字、斜辺に直線を置く。L 字は 90 度、
  ///   直線は 45 度回した向き（横向き）で並べ、回して合わせる
  /// - 四角形：短い辺のある L 字 2 本（形も向きも違う）と、長さの違う直線 2 本で作る。
  ///   上の辺と右の辺の上の方に L 字（┐）、下の辺と左の辺の下の方に L 字（└）、
  ///   右と左の辺の残りに直線を置く。L 字の 1 本と直線の 1 本は 90 度回して合わせ、
  ///   残りは動かすだけで合う
  factory TutorialStep.layout(TutorialShape shape, Rect area) {
    final center = area.center;
    final side = shape == TutorialShape.triangle
        ? math.min(area.width, area.height) * 0.7
        : math.min(area.width, area.height) * 0.65;
    final topLeft = center - Offset(side / 2, side / 2);
    final topRight = topLeft + Offset(side, 0);
    final bottomLeft = topLeft + Offset(0, side);
    final bottomRight = topLeft + Offset(side, side);

    /// 置く所の形を、中心を原点にして [presentedRotation] だけ戻した形
    List<Offset> presented(List<Offset> slot, double presentedRotation) {
      final c = _boundsCenter(slot);
      return [for (final p in slot) _rotate(p - c, -presentedRotation)];
    }

    TutorialStep build(List<TutorialSegment> edges, List<List<Offset>> slots,
        List<double> presentedRotations) {
      final shapes = [
        for (var i = 0; i < slots.length; i++)
          presented(slots[i], presentedRotations[i]),
      ];
      return TutorialStep(
        shape: shape,
        edges: edges,
        slots: slots,
        strokeShapes: shapes,
        strokePaths: [
          for (var i = 0; i < shapes.length; i++)
            tutorialWobble(shapes[i], seed: shape.index * 10 + i + 1),
        ],
      );
    }

    switch (shape) {
      case TutorialShape.triangle:
        return build(
          [
            TutorialSegment(topLeft, bottomLeft),
            TutorialSegment(bottomLeft, bottomRight),
            TutorialSegment(topLeft, bottomRight),
          ],
          [
            [topLeft, bottomLeft, bottomRight],
            [topLeft, bottomRight],
          ],
          [math.pi / 2, math.pi / 4],
        );
      case TutorialShape.square:
        // L 字の短い辺の長さ（2 本で変え、直線の長さも変える）
        final rightJoint = topRight + Offset(0, side * 0.3);
        final leftJoint = bottomLeft - Offset(0, side * 0.45);
        return build(
          [
            TutorialSegment(topLeft, topRight),
            TutorialSegment(topRight, bottomRight),
            TutorialSegment(bottomRight, bottomLeft),
            TutorialSegment(bottomLeft, topLeft),
          ],
          [
            [topLeft, topRight, rightJoint],
            [bottomRight, bottomLeft, leftJoint],
            [rightJoint, bottomRight],
            [leftJoint, topLeft],
          ],
          [math.pi / 2, 0.0, math.pi / 2, 0.0],
        );
    }
  }
}

/// 重なったとみなす、点のずれの上限（論理ピクセル）
double tutorialFitTolerance(double edgeLength) =>
    math.max(20.0, edgeLength * 0.12);

/// 軌跡の点が、置く所の点のそれぞれ近くにあり、形も同じか（逆の順でもよい）
///
/// 長さの違う直線や L 字は、近くに置いても重なったとみなさない
/// （辺の長さの差が [tolerance] の半分を超えたら、違う形とする）
bool strokeFitsSlot(List<Offset> stroke, List<Offset> slot, double tolerance) {
  if (stroke.length != slot.length) return false;
  bool matches(List<Offset> target) {
    for (var i = 0; i < stroke.length; i++) {
      if ((stroke[i] - target[i]).distance > tolerance) return false;
    }
    for (var i = 0; i + 1 < stroke.length; i++) {
      final strokeLength = (stroke[i + 1] - stroke[i]).distance;
      final targetLength = (target[i + 1] - target[i]).distance;
      if ((strokeLength - targetLength).abs() > tolerance / 2) return false;
    }
    return true;
  }

  return matches(slot) || matches(slot.reversed.toList());
}

/// 軌跡が重なっている置く所と、その軌跡（置く所の番号 → 軌跡の番号）
///
/// 1 本の軌跡は 1 つの置く所にだけ数える
Map<int, int> fittedSlots(List<TutorialStroke> strokes, TutorialStep step) {
  final tolerance = tutorialFitTolerance(step.edgeLength);
  final result = <int, int>{};
  for (var slot = 0; slot < step.slots.length; slot++) {
    for (var s = 0; s < strokes.length; s++) {
      if (result.containsValue(s)) continue;
      if (strokeFitsSlot(strokes[s].points, step.slots[slot], tolerance)) {
        result[slot] = s;
        break;
      }
    }
  }
  return result;
}

/// 案内のカードに出す、次にすること
enum TutorialHint {
  /// 一覧の軌跡をキャンバスに置く
  place('下の軌跡を上へドラッグして、キャンバスに置きましょう'),

  /// 置いた軌跡が重なったので、一覧に残っている軌跡も置く
  placeRest('残りの軌跡も、上へドラッグして置きましょう'),

  /// 置いた軌跡を選ぶ（選んだ軌跡だけを動かせる）
  select('置いた軌跡をタップして選びましょう'),

  /// 選んだ軌跡を回して、点線と同じ向きにする
  rotate('右上の丸をドラッグして回し、点線と同じ向きにしましょう'),

  /// 選んだ軌跡を、点線に重なる所まで動かす
  move('選んだ軌跡をドラッグして、点線に重ねましょう'),

  /// 点線がすべて埋まった
  done('できました！');

  const TutorialHint(this.message);
  final String message;
}

/// 今の状態から、次にすることを決める
///
/// [selected] は選んでいる軌跡の番号（選んでいなければ null）、[remaining] は一覧に
/// 残っている練習用の軌跡の本数。
/// 向きが違えば回す、向きが合っていて場所が違えば動かす、と案内する
/// （軌跡は中心のまわりに回るので、どちらを先にしてもよい）
TutorialHint tutorialHintFor({
  required List<TutorialStroke> strokes,
  required TutorialStep step,
  required int? selected,
  required int remaining,
}) {
  final fitted = fittedSlots(strokes, step);
  if (fitted.length == step.slots.length) return TutorialHint.done;

  final unfitted = [
    for (var s = 0; s < strokes.length; s++)
      if (!fitted.containsValue(s)) s,
  ];
  if (unfitted.isEmpty) {
    return strokes.isEmpty || remaining == 0
        ? TutorialHint.place
        : TutorialHint.placeRest;
  }
  if (selected == null || !unfitted.contains(selected)) {
    return TutorialHint.select;
  }

  // 選んだ軌跡と同じ形（点の数）の、まだ埋まっていない置く所のどれかと向きが合っていれば
  // 動かす、どれとも合っていなければ回す
  final stroke = strokes[selected];
  final open = [
    for (var i = 0; i < step.slots.length; i++)
      if (!fitted.containsKey(i) && step.slots[i].length == stroke.shape.length)
        i,
  ];
  if (open.isEmpty) return TutorialHint.move;
  final tolerance = tutorialFitTolerance(step.edgeLength);
  final rightDirection = open.any((i) => strokeFitsSlot(
      stroke.pointsAt(step.slotCenter(i)), step.slots[i], tolerance));
  return rightDirection ? TutorialHint.move : TutorialHint.rotate;
}
