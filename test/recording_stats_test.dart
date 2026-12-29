import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/recording_stats.dart';

Future<void> _pump(WidgetTester tester, RecordingStats stats,
    {double textScale = 1.0}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(body: Center(child: stats)),
    ),
  ));
}

void main() {
  testWidgets('距離・歩数・時間を、名前を添えて出す', (tester) async {
    await _pump(
      tester,
      const RecordingStats(
        distanceKm: 1.234,
        steps: 1234,
        stepsLabel: '推定歩数',
        elapsed: Duration(minutes: 12, seconds: 34),
        width: 232,
      ),
    );

    for (final text in ['1.23 km', '1,234 歩', '0:12:34', '距離', '推定歩数', '時間']) {
      expect(find.text(text), findsOneWidget);
    }
    // モードの切り替えと同じ幅で、高さもほぼ同じ（切り替えは 48）
    final size = tester.getSize(find.byType(RecordingStats));
    expect(size.width, 232);
    expect(size.height, lessThanOrEqualTo(56));
  });

  testWidgets('文字を大きくしても、桁が増えても、はみ出さない', (tester) async {
    await _pump(
      tester,
      const RecordingStats(
        distanceKm: 123.456,
        steps: 1234567,
        stepsLabel: '推定歩数',
        elapsed: Duration(hours: 12, minutes: 34, seconds: 56),
        width: 232,
      ),
      textScale: 2.0,
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(RecordingStats)).width, 232);
  });
}
