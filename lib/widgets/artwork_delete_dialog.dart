import 'package:flutter/material.dart';

import 'adaptive_dialog_action.dart';

/// 作品を削除してよいかを確かめる（ギャラリーの長押しと、作品詳細のメニューで使う）
///
/// 削除するときは true を返す
Future<bool> confirmArtworkDelete(BuildContext context) async {
  final confirmed = await showAdaptiveDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog.adaptive(
      title: const Text('作品を削除しますか？'),
      content: const Text(
        '削除した作品は元に戻せません。共有しているときは、リンクからも見られなくなります。'
        '作品に使った軌跡は残ります。',
      ),
      actions: [
        adaptiveDialogAction(
          context: dialogContext,
          label: 'キャンセル',
          onPressed: () => Navigator.pop(dialogContext, false),
        ),
        adaptiveDialogAction(
          context: dialogContext,
          label: '削除',
          isDestructive: true,
          onPressed: () => Navigator.pop(dialogContext, true),
        ),
      ],
    ),
  );
  return confirmed == true;
}
