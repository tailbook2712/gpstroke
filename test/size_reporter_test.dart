import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/widgets/size_reporter.dart';

Widget _box(double height, ValueChanged<Size> onSizeChanged) => Center(
      child: SizeReporter(
        onSizeChanged: onSizeChanged,
        child: SizedBox(width: 100, height: height),
      ),
    );

void main() {
  testWidgets('描画の後に、子の大きさを知らせる', (tester) async {
    final sizes = <Size>[];
    await tester.pumpWidget(_box(40, sizes.add));

    expect(sizes, [const Size(100, 40)]);
  });

  testWidgets('大きさが変わったときだけ、もう一度知らせる', (tester) async {
    final sizes = <Size>[];
    await tester.pumpWidget(_box(40, sizes.add));
    await tester.pumpWidget(_box(40, sizes.add));
    await tester.pumpWidget(_box(60, sizes.add));

    expect(sizes, [const Size(100, 40), const Size(100, 60)]);
  });
}
