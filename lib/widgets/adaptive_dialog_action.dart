import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// `AlertDialog.adaptive` に並べるボタン（デザイン定義書の「ダイアログ・ボトムシート」）
///
/// iOS では iOS のダイアログのボタン（CupertinoDialogAction）、それ以外では TextButton にする。
/// [isDestructive] は取り消せない操作のボタン（iOS では赤、それ以外では error の色）、
/// [isDefault] は iOS で太字にする、おすすめの操作のボタン
Widget adaptiveDialogAction({
  required BuildContext context,
  required String label,
  required VoidCallback onPressed,
  bool isDestructive = false,
  bool isDefault = false,
}) {
  switch (Theme.of(context).platform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      return CupertinoDialogAction(
        onPressed: onPressed,
        isDestructiveAction: isDestructive,
        isDefaultAction: isDefault,
        child: Text(label),
      );
    default:
      return TextButton(
        onPressed: onPressed,
        style: isDestructive
            ? TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error)
            : null,
        child: Text(label),
      );
  }
}
