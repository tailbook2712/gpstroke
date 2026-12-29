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
}
