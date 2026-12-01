import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/adaptive_progress_indicator.dart';

Future<void> _pump(WidgetTester tester, TargetPlatform platform) =>
    tester.pumpWidget(MaterialApp(
      theme: AppTheme.light().copyWith(platform: platform),
      home: const Center(
        child: AdaptiveProgressIndicator(color: AppTheme.onBrand),
      ),
    ));

void main() {
  testWidgets('iOS では iOS の回る印を、指定した色で出す', (tester) async {
    await _pump(tester, TargetPlatform.iOS);

    final indicator = tester.widget<CupertinoActivityIndicator>(
        find.byType(CupertinoActivityIndicator));
    expect(indicator.color, AppTheme.onBrand);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Android では Material の円を、指定した色で出す', (tester) async {
    await _pump(tester, TargetPlatform.android);

    final indicator = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator));
    expect(indicator.color, AppTheme.onBrand);
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
  });
}
