import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/presentation/widgets/bottom_sheet/base_bottom_sheet.widget.dart';
import 'package:immich_ui/immich_ui.dart';

bool shouldDismissViewer({required double dragDy, required double velocityY}) {
  return (dragDy > ImmichMotion.dismissDistance && velocityY >= -200.0) ||
      (velocityY > ImmichMotion.dismissVelocity && dragDy > 24.0);
}

void main() {
  group('Viewer & Sheet Motion Behavior', () {
    test('dismiss threshold requires either sufficient distance or downward fling velocity', () {
      // Short slow drag does not dismiss
      expect(shouldDismissViewer(dragDy: 60.0, velocityY: 120.0), isFalse);

      // Long drag past threshold dismisses even with small velocity
      expect(shouldDismissViewer(dragDy: 120.0, velocityY: 20.0), isTrue);

      // Strong upward reversal cancels dismiss even slightly past distance
      expect(shouldDismissViewer(dragDy: 110.0, velocityY: -350.0), isFalse);

      // Fast downward flick past 24px dismisses immediately
      expect(shouldDismissViewer(dragDy: 40.0, velocityY: 800.0), isTrue);
    });

    test('springSimulation settles cleanly to target endpoint', () {
      final sim = ImmichMotion.springSimulation(ImmichMotion.gesture, 0.0, 1.0, 0.0);
      expect(sim.x(0.0), closeTo(0.0, 1e-6));
      expect(sim.x(1.0), closeTo(1.0, 1e-2));
      expect(sim.isDone(2.0), isTrue);
    });

    test('rubberBand monotonically compresses extreme overscroll within bounds', () {
      final small = ImmichMotion.rubberBand(50.0, 400.0);
      final large = ImmichMotion.rubberBand(500.0, 400.0);
      expect(small, greaterThan(0.0));
      expect(large, greaterThan(small));
      expect(large, lessThanOrEqualTo(400.0 * ImmichMotion.maxBoundaryDragRatio + 1e-6));
      expect(ImmichMotion.rubberBand(-50.0, 400.0), closeTo(-small, 1e-6));
    });

    test('computeBottomSheetSnapSizes returns strictly increasing sizes or null', () {
      expect(
        computeBottomSheetSnapSizes(minChildSize: 0.15, initialChildSize: 0.35, maxChildSize: 0.65),
        equals([0.15, 0.35, 0.65]),
      );

      expect(
        computeBottomSheetSnapSizes(minChildSize: 0.15, initialChildSize: 0.15, maxChildSize: 0.65),
        equals([0.15, 0.65]),
      );

      expect(
        computeBottomSheetSnapSizes(minChildSize: 0.5, initialChildSize: 0.5, maxChildSize: 0.5),
        isNull,
      );
    });
  });
}
