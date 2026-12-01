import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/artwork_delete_dialog.dart';

/// 削除の確認を開き、押したボタンの結果を [results] に入れる
Future<void> _open(WidgetTester tester, List<bool> results,
    {TargetPlatform platform = TargetPlatform.android}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light().copyWith(platform: platform),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async =>
                results.add(await confirmArtworkDelete(context)),
            child: const Text('開く'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('タイトルは問いかけで、元に戻せないことを伝える', (tester) async {
    await _open(tester, []);

    expect(find.text('作品を削除しますか？'), findsOneWidget);
    expect(find.textContaining('元に戻せません'), findsOneWidget);
  });

  testWidgets('「削除」で true、「キャンセル」で false を返す', (tester) async {
    final results = <bool>[];

    await _open(tester, results);
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();

    expect(results, [true, false]);
  });

  testWidgets('iOS では iOS の見た目のダイアログにする', (tester) async {
    await _open(tester, [], platform: TargetPlatform.iOS);

    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
  });
}
