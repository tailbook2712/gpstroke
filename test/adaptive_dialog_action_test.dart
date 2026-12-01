import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/adaptive_dialog_action.dart';

Future<Widget> _actionOn(WidgetTester tester, TargetPlatform platform,
    {bool isDestructive = false}) async {
  late Widget action;
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light().copyWith(platform: platform),
    home: Builder(builder: (context) {
      action = adaptiveDialogAction(
        context: context,
        label: '削除',
        isDestructive: isDestructive,
        onPressed: () {},
      );
      return const SizedBox.shrink();
    }),
  ));
  return action;
}

void main() {
  testWidgets('iOS では iOS のダイアログのボタンにする', (tester) async {
    final action =
        await _actionOn(tester, TargetPlatform.iOS, isDestructive: true);
    expect(action, isA<CupertinoDialogAction>());
    expect((action as CupertinoDialogAction).isDestructiveAction, isTrue);
  });

  testWidgets('Android では TextButton にし、取り消せない操作は error の色にする',
      (tester) async {
    final action =
        await _actionOn(tester, TargetPlatform.android, isDestructive: true);
    expect(action, isA<TextButton>());
    final color = (action as TextButton)
        .style
        ?.foregroundColor
        ?.resolve(<WidgetState>{});
    expect(color, AppTheme.light().colorScheme.error);
  });
}
