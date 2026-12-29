import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 横に流れる一覧の中に置き、上へ引くとすぐドラッグが始まる部品（#124）
///
/// - 作品の制作の軌跡一覧で、軌跡をキャンバス（一覧の上にある）へ引いて置くのに使う。
///   以前は長押ししてから引く形だったが、見出しの「ドラッグして配置」のとおりに
///   引いても一覧が流れるだけで、置き方に気づかない人がいた
/// - 縦の動きだけを拾う（[Draggable.affinity] を縦にする）ので、横に引けば
///   今までどおり一覧が流れる。長押ししてから上へ引いても置ける。
///   下へ引いてもドラッグは始まるが、一覧は画面の下端にあるので置く先は無い
/// - 引き始めに軽く振動させる（以前の長押しで始まるドラッグと同じ）
/// - タップは [onTap] に渡す（軌跡の地図を開く）
class UpwardDraggable<T extends Object> extends StatelessWidget {
  const UpwardDraggable({
    super.key,
    required this.data,
    required this.feedback,
    required this.child,
    this.childWhenDragging,
    this.dragAnchorStrategy = childDragAnchorStrategy,
    this.onTap,
    this.onDragStarted,
    this.onDragCanceled,
  });

  /// 置いた先（DragTarget）に渡すもの
  final T data;

  /// 引いている間、指について動くもの
  final Widget feedback;

  /// 一覧に出すもの
  final Widget child;

  /// 引いている間、一覧の元の場所に出すもの（無ければ [child] のまま）
  final Widget? childWhenDragging;

  /// [feedback] を指に対してどこに出すか
  final DragAnchorStrategy dragAnchorStrategy;

  /// タップしたとき
  final VoidCallback? onTap;

  /// 引き始めたとき（振動させた後に呼ぶ）
  final VoidCallback? onDragStarted;

  /// 置く先（DragTarget）の無いところで離したとき
  final VoidCallback? onDragCanceled;

  @override
  Widget build(BuildContext context) {
    return Draggable<T>(
      data: data,
      affinity: Axis.vertical,
      dragAnchorStrategy: dragAnchorStrategy,
      feedback: feedback,
      childWhenDragging: childWhenDragging,
      onDragStarted: () {
        HapticFeedback.selectionClick();
        onDragStarted?.call();
      },
      onDraggableCanceled: onDragCanceled == null
          ? null
          : (velocity, offset) => onDragCanceled!(),
      child: GestureDetector(onTap: onTap, child: child),
    );
  }
}
