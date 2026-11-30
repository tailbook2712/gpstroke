import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/widgets/google_sign_in_button.dart';

Future<void> _pump(WidgetTester tester,
    {TargetPlatform platform = TargetPlatform.android,
    VoidCallback? onPressed}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light().copyWith(platform: platform),
    home: Scaffold(
      body: Center(
        child: GoogleSignInButton(onPressed: onPressed ?? () {}),
      ),
    ),
  ));
  // テーマを切り替えたときのアニメーションが終わるまで待つ
  await tester.pumpAndSettle();
}

ButtonStyle _styleOf(WidgetTester tester) =>
    tester.widget<OutlinedButton>(find.byType(OutlinedButton)).style!;

void main() {
  testWidgets('「Google でログイン」と、正式な Google の G を出す', (tester) async {
    await _pump(tester);

    expect(find.text('Google でログイン'), findsOneWidget);
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, GoogleSignInButton.logoAsset);
  });

  testWidgets('色はガイドラインの light（白の塗り・#747775 の枠線・#1F1F1F の文字）',
      (tester) async {
    await _pump(tester);
    final style = _styleOf(tester);

    expect(style.backgroundColor?.resolve({}), const Color(0xFFFFFFFF));
    expect(style.foregroundColor?.resolve({}), const Color(0xFF1F1F1F));
    expect(style.side?.resolve({})?.color, const Color(0xFF747775));
    expect(style.shape?.resolve({}), isA<StadiumBorder>());
    // 文字の大きさと太さは 14/20・Medium（テーマの labelLarge）
    final textStyle = style.textStyle?.resolve({});
    expect(textStyle?.fontSize, 14);
    expect(textStyle?.fontWeight, FontWeight.w500);
  });

  testWidgets('左右の余白は、iOS が 16、Android が 12', (tester) async {
    await _pump(tester, platform: TargetPlatform.iOS);
    expect(_styleOf(tester).padding?.resolve({}),
        const EdgeInsets.only(left: 16, right: 16));

    await _pump(tester, platform: TargetPlatform.android);
    expect(_styleOf(tester).padding?.resolve({}),
        const EdgeInsets.only(left: 12, right: 12));
  });

  testWidgets('押すと onPressed を呼ぶ', (tester) async {
    var pressed = 0;
    await _pump(tester, onPressed: () => pressed++);

    await tester.tap(find.byType(GoogleSignInButton));
    expect(pressed, 1);
  });
}
