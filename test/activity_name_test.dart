import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/tcx_parser.dart';

void main() {
  test('アクティビティの種類を、Apple Watch と同じ日本語の名前にする', () {
    expect(activityNameFor('Running'), 'ランニング');
    expect(activityNameFor('Biking'), 'サイクリング');
    expect(activityNameFor('Walking'), 'ウォーキング');
    expect(activityNameFor('Hiking'), 'ハイキング');
  });

  test('ほかの種類や、種類が分からないときは「アクティビティ」にする', () {
    expect(activityNameFor('Other'), 'アクティビティ');
    expect(activityNameFor(null), 'アクティビティ');
  });
}
