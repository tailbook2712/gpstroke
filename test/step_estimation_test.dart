import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/utils/step_estimation.dart';

void main() {
  group('estimateSteps', () {
    test('歩幅（身長 × 0.413）で距離を割り、端数は切り捨てる', () {
      // 身長 100 cm → 歩幅 0.413 m
      expect(estimateSteps(4130, 100), 10000);
      expect(estimateSteps(4130.4, 100), 10000); // 10000.97 歩
      // 身長 170 cm → 歩幅 0.7021 m
      expect(estimateSteps(1000, 170), 1424);
    });

    test('距離や身長が 0 以下なら 0 歩', () {
      expect(estimateSteps(0, 170), 0);
      expect(estimateSteps(-10, 170), 0);
      expect(estimateSteps(1000, 0), 0);
    });
  });

  group('stepsPerSegment', () {
    test('歩数計の歩数は距離の比で按分し、合計を一致させる', () {
      expect(stepsPerSegment([1.0, 3.0], measuredSteps: 1000, heightCm: 170),
          [250, 750]);

      final split =
          stepsPerSegment([1.0, 1.0, 1.0], measuredSteps: 1000, heightCm: 170);
      expect(split, [333, 333, 334]);
      expect(split.fold<int>(0, (a, b) => a + b), 1000);
    });

    test('距離がすべて 0 なら、歩数計の歩数は最後の区間に入れる', () {
      expect(stepsPerSegment([0.0, 0.0], measuredSteps: 30, heightCm: 170),
          [0, 30]);
    });

    test('歩数計の歩数が無ければ、区間ごとに距離と身長から推定する', () {
      expect(stepsPerSegment([0.413, 0.826], heightCm: 100), [1000, 2000]);
    });
  });
}
