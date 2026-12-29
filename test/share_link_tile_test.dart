import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/share_link_tile.dart';

const _url = 'https://gpstroke.web.app/s/abcdefghijklmnopqrst';

void main() {
  // クリップボードに書いた文字（プラットフォームのチャンネルを差し替えて受け取る）
  String? copied;

  setUp(() {
    copied = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> pumpTile(WidgetTester tester, VoidCallback onCopied) =>
      tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ShareLinkTile(url: _url, onCopied: onCopied),
        ),
      ));

  testWidgets('リンクを省略せずに出し、コピーのアイコンを付ける', (tester) async {
    await pumpTile(tester, () {});

    expect(find.text(_url), findsOneWidget);
    expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
  });

  testWidgets('行をタップすると、リンクをコピーしてから知らせる', (tester) async {
    String? copiedWhenNotified;
    await pumpTile(tester, () => copiedWhenNotified = copied);

    await tester.tap(find.text(_url));
    await tester.pump();

    expect(copied, _url);
    expect(copiedWhenNotified, _url);
  });

  testWidgets('コピーのアイコンを押してもコピーする', (tester) async {
    var notified = 0;
    await pumpTile(tester, () => notified++);

    await tester.tap(find.byIcon(Icons.copy_rounded));
    await tester.pump();

    expect(copied, _url);
    expect(notified, 1);
  });
}
