import 'package:flutter/material.dart';

import '../utils/trajectory_sort.dart';

/// 軌跡の並び順を選ぶチップ（作品の制作の軌跡一覧の見出しに置く。#64）
///
/// - デザイン定義書の「2〜5 個から 1 つを選ぶ：SegmentedButton かチップ」に従い、
///   押すと並び順のメニューが開く ▾ 付きのチップにする（5 つを並べる幅は無いため）
/// - 見出しの行になじむよう、チップの背景と角丸は付けない（押したときの波紋も四角）。
///   背景が無いので、左の説明の文字（onSurfaceVariant）と見分けて押せると分かるよう、
///   文字とアイコンは primary にする。
///   文字はチップの labelMedium、文字と並べるアイコンは 20
/// - 高さは Material 3 のチップと同じ [height]。パネルの高さに収めるため、
///   タップできる範囲も [height] にしている（定義書の 48 より小さい）
class TrajectorySortChip extends StatelessWidget {
  const TrajectorySortChip({
    super.key,
    required this.order,
    required this.onSelected,
    this.isLocating = false,
  });

  /// 選んでいる並び順
  final TrajectorySortOrder order;

  /// メニューで並び順を選んだとき（選び直したときも呼ぶ。近い順は現在地を取り直すため）
  final ValueChanged<TrajectorySortOrder> onSelected;

  /// 近い順のための現在地を取得中か。取得中はアイコンを読み込み中の表示にし、押せなくする
  final bool isLocating;

  /// チップの高さ（Material 3 のチップの高さ）
  static const double height = 32;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final foreground = colorScheme.primary;
    return MenuAnchor(
      menuChildren: [
        for (final option in TrajectorySortOrder.values)
          MenuItemButton(
            // 選んでいる並び順に印を付ける（ほかは同じ幅を空けて文字の位置を揃える）
            leadingIcon: option == order
                ? const Icon(Icons.check_rounded)
                : const SizedBox.square(dimension: 24),
            onPressed: () => onSelected(option),
            child: Text(option.menuLabel),
          ),
      ],
      builder: (context, controller, child) => ActionChip(
        tooltip: '並び順',
        onPressed: isLocating
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
        avatar: isLocating
            ? const Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              )
            : const Icon(Icons.sort_rounded),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(order.label),
            Icon(Icons.arrow_drop_down_rounded, size: 20, color: foreground),
          ],
        ),
        labelStyle: textTheme.labelMedium?.copyWith(color: foreground),
        // 20 のアイコンでも Material 3 のチップの高さ（32）になるよう、上下の余白を詰める
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        labelPadding: const EdgeInsets.only(left: 4),
        iconTheme: IconThemeData(size: 20, color: foreground),
        // 背景・枠・角丸を付けない（Material 3 の ActionChip は、背景を指定しなければ透明）
        side: BorderSide.none,
        shape: const RoundedRectangleBorder(),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
