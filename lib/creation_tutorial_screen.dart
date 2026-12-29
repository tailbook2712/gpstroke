import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'creation_tutorial.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'widgets/upward_draggable.dart';

/// 作品制作のチュートリアル（#189）
///
/// 雛形の図形（三角形 → 四角形）の辺をすべて点線で描いたキャンバスに、練習用の軌跡
/// （L 字と直線）を自分で置いて、回して、動かして重ね、2 本を組み合わせて形を作る。
/// 点線がすべて埋まると、少し待って次の雛形に進む（「次へ」でも進める）。
///
/// 見た目と操作は作品制作のキャンバスに合わせる（下の一覧から上へドラッグして置く、
/// タップで選ぶ、選んだ軌跡をドラッグで動かす、右上の丸で回す）。
/// 練習用の軌跡はこの画面の中だけで使い、保存の処理には一切触れない
class CreationTutorialScreen extends StatefulWidget {
  const CreationTutorialScreen({super.key});

  @override
  State<CreationTutorialScreen> createState() => _CreationTutorialScreenState();
}

class _CreationTutorialScreenState extends State<CreationTutorialScreen> {
  /// 画面下部のパネルの高さ（作品制作のキャンバスと同じ。セーフエリアを除く）
  static const double _bottomPanelHeight = 120.0;

  /// 選んだ軌跡の枠の一辺（作品制作のキャンバスの trajectorySize と同じ）
  static const double _selectionBoxSide = 100.0;

  /// 回転ハンドルの見た目の大きさと、指で触れる範囲（作品制作のキャンバスと同じ）
  static const double _handleSize = 28.0;
  static const double _handleHitSize = 48.0;

  /// 雛形を、案内のカードに隠れない所に置くための上の余白
  static const double _guideCardReserve = 128.0;

  /// 点線の辺が埋まってから、次の雛形に進むまでの間
  static const Duration _advanceDelay = Duration(milliseconds: 1500);

  static const List<TutorialShape> _shapes = TutorialShape.values;

  int _stepIndex = 0;
  TutorialStep? _step;
  Size? _laidOutFor;

  /// キャンバスに置いた練習用の軌跡（後ろほど手前に描く）
  final List<TutorialStroke> _strokes = [];

  /// 一覧に残っている練習用の軌跡（[TutorialStep.strokeShapes] の番号）
  List<int> _remaining = [];

  int? _selected;
  bool _isMoving = false;
  bool _isRotating = false;
  double _rotationStartAngle = 0.0;
  double _rotationAtStart = 0.0;

  Timer? _advanceTimer;
  final GlobalKey _canvasKey = GlobalKey();

  bool get _finished => _stepIndex >= _shapes.length;

  @override
  void dispose() {
    _advanceTimer?.cancel();
    super.dispose();
  }

  /// キャンバスの大きさに合わせて、今の雛形を置く（大きさが変わったら置き直す）
  void _ensureStep(Size canvasSize) {
    if (_step != null && _laidOutFor == canvasSize) return;
    final shape = _shapes[math.min(_stepIndex, _shapes.length - 1)];
    final area = Rect.fromLTRB(
      AppSpacing.lg,
      _guideCardReserve,
      canvasSize.width - AppSpacing.lg,
      canvasSize.height - AppSpacing.lg,
    );
    _step = TutorialStep.layout(shape, area);
    _laidOutFor = canvasSize;
    if (!_finished) {
      _strokes.clear();
      _selected = null;
      _remaining = [
        for (var i = 0; i < _step!.strokeShapes.length; i++) i,
      ];
    }
  }

  /// 次の雛形へ進む（最後の雛形のあとは、おわりの案内を出す）
  void _next() {
    _advanceTimer?.cancel();
    if (!mounted || _finished) return;
    setState(() {
      _stepIndex++;
      _selected = null;
      _isMoving = false;
      _isRotating = false;
      if (!_finished) _step = null; // 次の build で置き直す
    });
  }

  /// 点線の辺がすべて埋まっていれば、少し待って次の雛形へ進む
  void _scheduleAdvanceIfDone() {
    _advanceTimer?.cancel();
    final step = _step;
    if (_finished || step == null) return;
    if (fittedSlots(_strokes, step).length == step.slots.length) {
      _advanceTimer = Timer(_advanceDelay, _next);
    }
  }

  // ─── キャンバスの操作 ───

  Offset _clampToCanvas(Offset point) {
    final size = _laidOutFor ?? Size.zero;
    return Offset(
      point.dx.clamp(0.0, size.width),
      point.dy.clamp(0.0, size.height),
    );
  }

  /// 指が軌跡に触れているか（線の近く、または作品制作と同じ中心の周りの範囲）
  bool _hits(TutorialStroke stroke, Offset point) {
    const touchHalf = _selectionBoxSide * 1.5 / 2;
    final fromCenter = point - stroke.position;
    return stroke.distanceTo(point) <= 24.0 ||
        (fromCenter.dx.abs() <= touchHalf && fromCenter.dy.abs() <= touchHalf);
  }

  /// 一覧の軌跡をキャンバスに置く（ドラッグのプレビューの中心に、軌跡の中心を合わせる）
  void _place(int strokeIndex, Offset feedbackTopLeft) {
    final step = _step;
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (step == null || box == null || _finished) return;
    final side = tutorialShapeSide(step.strokeShapes[strokeIndex]);
    final center =
        box.globalToLocal(feedbackTopLeft) + Offset(side / 2, side / 2);
    setState(() {
      _remaining.remove(strokeIndex);
      _strokes.add(step.strokeAt(strokeIndex, _clampToCanvas(center)));
      _selected = _strokes.length - 1;
    });
    _scheduleAdvanceIfDone();
  }

  /// タップした軌跡を選んで手前に出す（何も無い所なら選ぶのをやめる）
  void _onTap(Offset point) {
    if (_finished) return;
    int? hit;
    for (var i = _strokes.length - 1; i >= 0; i--) {
      if (_hits(_strokes[i], point)) {
        hit = i;
        break;
      }
    }
    setState(() {
      if (hit == null) {
        _selected = null;
      } else {
        _strokes.add(_strokes.removeAt(hit));
        _selected = _strokes.length - 1;
      }
    });
  }

  /// 選んだ軌跡に触れてドラッグしたときだけ動かす（作品制作のキャンバスと同じ）
  void _onPanStart(Offset point) {
    final selected = _selected;
    if (_finished || selected == null) return;
    if (_hits(_strokes[selected], point)) {
      _advanceTimer?.cancel();
      _isMoving = true;
    }
  }

  void _onPanUpdate(Offset delta) {
    final selected = _selected;
    if (!_isMoving || selected == null) return;
    setState(() {
      _strokes[selected].position =
          _clampToCanvas(_strokes[selected].position + delta);
    });
  }

  void _onPanEnd() {
    if (!_isMoving) return;
    setState(() => _isMoving = false);
    _scheduleAdvanceIfDone();
  }

  double _angleFromCenter(TutorialStroke stroke, Offset globalPosition) {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(globalPosition) ?? globalPosition;
    final d = local - stroke.position;
    return math.atan2(d.dy, d.dx);
  }

  void _onRotateStart(DragStartDetails details) {
    final selected = _selected;
    if (selected == null) return;
    _advanceTimer?.cancel();
    final stroke = _strokes[selected];
    setState(() {
      _isRotating = true;
      _rotationStartAngle = _angleFromCenter(stroke, details.globalPosition);
      _rotationAtStart = stroke.rotation;
    });
  }

  void _onRotateUpdate(DragUpdateDetails details) {
    final selected = _selected;
    if (!_isRotating || selected == null) return;
    final stroke = _strokes[selected];
    setState(() {
      stroke.rotation = _rotationAtStart +
          _angleFromCenter(stroke, details.globalPosition) -
          _rotationStartAngle;
    });
  }

  void _onRotateEnd() {
    if (!_isRotating) return;
    setState(() => _isRotating = false);
    _scheduleAdvanceIfDone();
  }

  // ─── 画面 ───

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'チュートリアルを終える',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('作品の作り方'),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final bottomPadding = MediaQuery.paddingOf(context).bottom;
          final canvasSize = Size(
            constraints.maxWidth,
            math.max(0.0,
                constraints.maxHeight - _bottomPanelHeight - bottomPadding),
          );
          _ensureStep(canvasSize);
          return Column(
            children: [
              SizedBox.fromSize(size: canvasSize, child: _buildCanvas()),
              _buildBottomPanel(bottomPadding),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCanvas() {
    final step = _step!;
    final appColors = context.appColors;
    final selected = _selected;
    return DragTarget<int>(
      onAcceptWithDetails: (details) => _place(details.data, details.offset),
      builder: (context, candidateData, rejectedData) => ColoredBox(
        color: appColors.canvasBackground,
        child: Stack(
          key: _canvasKey,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _onTap(details.localPosition),
                onPanStart: (details) => _onPanStart(details.localPosition),
                onPanUpdate: (details) => _onPanUpdate(details.delta),
                onPanEnd: (_) => _onPanEnd(),
                onPanCancel: _onPanEnd,
                child: CustomPaint(
                  painter: _TutorialCanvasPainter(
                    step: step,
                    strokes: _strokes,
                    selected: _finished ? null : selected,
                    isRotating: _isRotating,
                    templateColor: appColors.canvasInk,
                    strokeColor: appColors.strokeNormal,
                    selectedColor: appColors.strokeHighlight,
                    rotatingColor: appColors.strokeRotating,
                  ),
                ),
              ),
            ),
            if (selected != null && !_finished)
              _buildRotationHandle(_strokes[selected]),
            Positioned(
              top: AppSpacing.sm,
              left: AppSpacing.sm,
              right: AppSpacing.sm,
              child: _buildGuideCard(),
            ),
          ],
        ),
      ),
    );
  }

  /// 選んだ軌跡の枠の右上に出す回転ハンドル（作品制作のキャンバスと同じ形）
  Widget _buildRotationHandle(TutorialStroke stroke) {
    final appColors = context.appColors;
    final color =
        _isRotating ? appColors.strokeRotating : appColors.strokeHighlight;
    const radius = _selectionBoxSide / 2 * math.sqrt2;
    final angle = -math.pi / 4 + stroke.rotation;
    final center = stroke.position +
        Offset(radius * math.cos(angle), radius * math.sin(angle));
    return Positioned(
      left: center.dx - _handleHitSize / 2,
      top: center.dy - _handleHitSize / 2,
      child: Tooltip(
        message: '回す',
        child: GestureDetector(
          key: const ValueKey('tutorial_rotation_handle'),
          behavior: HitTestBehavior.opaque,
          onPanStart: _onRotateStart,
          onPanUpdate: _onRotateUpdate,
          onPanEnd: (_) => _onRotateEnd(),
          onPanCancel: _onRotateEnd,
          child: SizedBox.square(
            dimension: _handleHitSize,
            child: Center(
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                elevation: 3,
                shape: CircleBorder(side: BorderSide(color: color, width: 2.0)),
                child: SizedBox.square(
                  dimension: _handleSize,
                  child:
                      Icon(Icons.rotate_right_rounded, size: 18, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// キャンバスの上の案内のカード（手順・次にすること・「次へ」）
  Widget _buildGuideCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final appColors = context.appColors;

    if (_finished) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('作品の作り方は以上です', style: textTheme.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '形を決めてから軌跡を合わせても、手持ちの軌跡の形から見立ててもかまいません。',
                style: textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('自分の軌跡で作ってみよう'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final step = _step!;
    final hint = tutorialHintFor(
      strokes: _strokes,
      step: step,
      selected: _selected,
      remaining: _remaining.length,
    );
    final isDone = hint == TutorialHint.done;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_stepIndex + 1} / ${_shapes.length}　${step.shape.label}',
                    style: textTheme.labelMedium
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      if (isDone) ...[
                        Icon(Icons.check_circle_rounded,
                            size: 20, color: appColors.success),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Expanded(
                        child: Text(hint.message, style: textTheme.bodyLarge),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            TextButton(onPressed: _next, child: const Text('次へ')),
          ],
        ),
      ),
    );
  }

  /// 画面下部のパネル（作品制作の軌跡リストと同じ形。練習用の軌跡を並べる）
  Widget _buildBottomPanel(double bottomPadding) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final step = _step!;
    final remaining = _finished ? const <int>[] : _remaining;
    return Material(
      color: colorScheme.surface,
      child: SizedBox(
        height: _bottomPanelHeight + bottomPadding,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 32),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '軌跡を上へドラッグして配置',
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelMedium
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: remaining.isEmpty
                    ? Center(
                        child: Text(
                          'すべての軌跡を置きました',
                          style: textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      )
                    : ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm),
                        children: [
                          for (final index in remaining)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs),
                              child: _buildDraggableTile(
                                  index,
                                  step.strokeShapes[index],
                                  step.strokePaths[index]),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 一覧の練習用の軌跡。上へ引くと、キャンバスに置かれる実寸のプレビューが出る
  Widget _buildDraggableTile(int index, List<Offset> shape, List<Offset> path) {
    final side = tutorialShapeSide(shape);
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    final tile = Container(
      key: ValueKey('tutorial_stroke_tile_$index'),
      width: 70,
      height: 85,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.small),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: CustomPaint(
        painter: _ShapePainter(
          shape: shape,
          path: path,
          color: appColors.strokeNormal,
          sizeFactor: 0.75,
        ),
      ),
    );
    return UpwardDraggable<int>(
      data: index,
      dragAnchorStrategy: (draggable, context, position) =>
          Offset(side / 2, math.max(side / 2, 56.0)),
      feedback: IgnorePointer(
        child: Opacity(
          opacity: 0.8,
          child: SizedBox.square(
            dimension: side,
            child: CustomPaint(
              painter: _ShapePainter(
                shape: shape,
                path: path,
                color: appColors.strokeHighlight,
                sizeFactor: 1.0,
              ),
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.5, child: tile),
      child: tile,
    );
  }
}

/// 練習用の軌跡の形を、枠の中央に描く（一覧のタイルと、ドラッグ中のプレビュー）
class _ShapePainter extends CustomPainter {
  _ShapePainter({
    required this.shape,
    required this.path,
    required this.color,
    required this.sizeFactor,
  });

  /// 中心を原点にした両端と角（大きさを決めるのに使う）
  final List<Offset> shape;

  /// 描く線（[shape] を軌跡のように揺らしたもの）
  final List<Offset> path;
  final Color color;

  /// 形を囲む正方形の一辺の、枠の短辺に対する割合（1.0 で実寸の枠いっぱい）
  final double sizeFactor;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) *
        sizeFactor /
        tutorialShapeSide(shape);
    final center = size.center(Offset.zero);
    _drawPolyline(canvas, [for (final p in path) center + p * scale],
        _strokePaint(color, 4.0));
  }

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.path != path ||
      oldDelegate.color != color ||
      oldDelegate.sizeFactor != sizeFactor;
}

/// チュートリアルのキャンバス（雛形の点線・置いた軌跡・選んだ軌跡の枠）
class _TutorialCanvasPainter extends CustomPainter {
  _TutorialCanvasPainter({
    required this.step,
    required this.strokes,
    required this.selected,
    required this.isRotating,
    required this.templateColor,
    required this.strokeColor,
    required this.selectedColor,
    required this.rotatingColor,
  });

  final TutorialStep step;
  final List<TutorialStroke> strokes;
  final int? selected;
  final bool isRotating;
  final Color templateColor;
  final Color strokeColor;
  final Color selectedColor;
  final Color rotatingColor;

  @override
  void paint(Canvas canvas, Size size) {
    // 雛形：すべての辺を点線で
    final templatePaint = _strokePaint(templateColor, 2.0);
    for (final edge in step.edges) {
      _drawDashedLine(canvas, edge, templatePaint);
    }

    // 置いた軌跡（選んだ軌跡は赤）
    for (var i = 0; i < strokes.length; i++) {
      _drawPolyline(canvas, strokes[i].drawnPoints,
          _strokePaint(i == selected ? selectedColor : strokeColor, 4.0));
    }

    // 選んだ軌跡の枠（回している間はオレンジ）
    final index = selected;
    if (index != null && index < strokes.length) {
      final stroke = strokes[index];
      canvas.save();
      canvas.translate(stroke.position.dx, stroke.position.dy);
      canvas.rotate(stroke.rotation);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: _CreationTutorialScreenState._selectionBoxSide,
          height: _CreationTutorialScreenState._selectionBoxSide,
        ),
        Paint()
          ..color = isRotating ? rotatingColor : selectedColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      canvas.restore();
    }
  }

  void _drawDashedLine(Canvas canvas, TutorialSegment edge, Paint paint) {
    const dash = 8.0;
    const gap = 6.0;
    final length = edge.length;
    if (length == 0) return;
    final direction = (edge.end - edge.start) / length;
    for (var t = 0.0; t < length; t += dash + gap) {
      canvas.drawLine(
        edge.start + direction * t,
        edge.start + direction * math.min(t + dash, length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TutorialCanvasPainter oldDelegate) => true;
}

Paint _strokePaint(Color color, double width) => Paint()
  ..color = color
  ..strokeWidth = width
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

void _drawPolyline(Canvas canvas, List<Offset> points, Paint paint) {
  if (points.length < 2) return;
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (final p in points.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(path, paint);
}
