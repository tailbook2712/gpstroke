import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/utils/display_format.dart';

void main() {
  test('距離は小数 2 桁で、単位との間に半角スペース', () {
    expect(formatDistanceKm(1.234), '1.23 km');
    expect(formatDistanceKm(0), '0.00 km');
    expect(formatDistanceKm(12.5), '12.50 km');
  });

  test('歩数は 3 桁ごとにカンマを入れる', () {
    expect(formatSteps(0), '0 歩');
    expect(formatSteps(987), '987 歩');
    expect(formatSteps(1234), '1,234 歩');
    expect(formatSteps(1234567), '1,234,567 歩');
  });

  test('経過時間は「時間:分:秒」', () {
    expect(formatElapsed(Duration.zero), '0:00:00');
    expect(formatElapsed(const Duration(minutes: 12, seconds: 34)), '0:12:34');
    expect(formatElapsed(const Duration(hours: 2, minutes: 3, seconds: 4)),
        '2:03:04');
    expect(formatElapsed(const Duration(seconds: -5)), '0:00:00');
  });

  test('一覧の日付は、今年なら月日だけ、去年以前なら年も付ける', () {
    final now = DateTime(2026, 12, 9, 10);
    expect(formatListDate(DateTime(2026, 12, 9, 8), now: now), '12/09');
    expect(formatListDate(DateTime(2026, 1, 2), now: now), '01/02');
    expect(formatListDate(DateTime(2025, 12, 31, 23, 59), now: now),
        '2025/12/31');
    expect(formatListDate(DateTime(2019, 3, 4), now: now), '2019/03/04');
  });
}
