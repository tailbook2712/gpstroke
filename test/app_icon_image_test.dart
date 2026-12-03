import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/widgets/app_icon_image.dart';

Future<void> _pump(WidgetTester tester, double size) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Center(child: AppIconImage(size: size))),
  ));
}

void main() {
  testWidgets('アプリアイコンの画像を、指定した大きさで出す', (tester) async {
    await _pump(tester, 96);

    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, AppIconImage.asset);
    expect(tester.getSize(find.byType(AppIconImage)), const Size(96, 96));
  });

  testWidgets('角の丸みは iOS のアイコンと同じ割合（一辺の 22.37%）', (tester) async {
    await _pump(tester, 140);

    final clip =
        tester.widget<ClipRSuperellipse>(find.byType(ClipRSuperellipse));
    expect(clip.borderRadius, BorderRadius.circular(140 * 0.2237));
  });

  testWidgets('飾りなので読み上げには出さない', (tester) async {
    await _pump(tester, 96);

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.excludeFromSemantics, isTrue);
  });
}
