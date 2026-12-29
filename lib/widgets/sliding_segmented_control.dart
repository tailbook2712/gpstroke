import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';

/// [SlidingSegmentedControl] の選択肢の 1 つ
class SlidingSegment<T> {
  const SlidingSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// 選択中の背景がスライドして移る切り替え（2〜3 個から 1 つを選ぶ）
///
/// - 押すか、指で左右にスライドして選ぶ
/// - [onSelected] は、選択中の選択肢をもう一度押したときにも呼ぶ（呼び出し側で、
///   選び直しの操作に使えるように）。スライドで選んだときは、選択が変わったときだけ呼ぶ
/// - 選択中の背景は Material 3 の小さな変化の時間（200ms）で動かす。端末で「視差効果を
///   減らす」「アニメーションを削除」が設定されているときは動かさない
class SlidingSegmentedControl<T> extends StatefulWidget {
  const SlidingSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.segmentWidth = 112,
  });

  final List<SlidingSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  /// 選択肢 1 つの幅
  final double segmentWidth;

  /// 選択肢の高さ（外側の余白を足すと、タップできる高さ 48 になる）
  static const double segmentHeight = 40;

  @override
  State<SlidingSegmentedControl<T>> createState() =>
      _SlidingSegmentedControlState<T>();
}

class _SlidingSegmentedControlState<T>
    extends State<SlidingSegmentedControl<T>> {
  // 指でスライドしている間に選んでいる選択肢（スライドしていなければ null）
  int? _dragIndex;

  int get _selectedIndex =>
      widget.segments.indexWhere((segment) => segment.value == widget.selected);

  int _indexAt(double dx) => (dx / widget.segmentWidth)
      .floor()
      .clamp(0, widget.segments.length - 1);

  void _onDragEnd() {
    final index = _dragIndex;
    setState(() => _dragIndex = null);
    if (index != null && index != _selectedIndex) {
      widget.onSelected(widget.segments[index].value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final count = widget.segments.length;
    final index = _dragIndex ?? _selectedIndex;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Material(
      color: colorScheme.surface,
      elevation: 3,
      shape: const StadiumBorder(),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) =>
              setState(() => _dragIndex = _indexAt(details.localPosition.dx)),
          onHorizontalDragUpdate: (details) {
            final next = _indexAt(details.localPosition.dx);
            if (next != _dragIndex) setState(() => _dragIndex = next);
          },
          onHorizontalDragEnd: (_) => _onDragEnd(),
          onHorizontalDragCancel: () => setState(() => _dragIndex = null),
          child: SizedBox(
            width: widget.segmentWidth * count,
            height: SlidingSegmentedControl.segmentHeight,
            child: Stack(
              children: [
                // 選択中の背景（スライドして移る）
                AnimatedAlign(
                  alignment: Alignment(
                      count <= 1 ? 0 : -1 + 2 * index / (count - 1), 0),
                  duration: reduceMotion ? Duration.zero : Durations.short4,
                  curve: Easing.standard,
                  child: Container(
                    width: widget.segmentWidth,
                    height: SlidingSegmentedControl.segmentHeight,
                    decoration: ShapeDecoration(
                      color: colorScheme.secondaryContainer,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
                // 押したときの波紋が選択中の背景の上に出るよう、透明な面に並べる
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        _buildSegment(context, widget.segments[i], i == index),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSegment(
      BuildContext context, SlidingSegment<T> segment, bool selected) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final color = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;
    return SizedBox(
      width: widget.segmentWidth,
      height: SlidingSegmentedControl.segmentHeight,
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => widget.onSelected(segment.value),
          child: Center(
            // 文字を大きくしてもはみ出さないよう、収まらなければ縮める
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (segment.icon != null) ...[
                    Icon(segment.icon, size: 20, color: color),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Text(segment.label,
                      style: textTheme.labelLarge?.copyWith(color: color)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
