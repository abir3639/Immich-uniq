import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_ui/immich_ui.dart';

void main() {
  group('ImmichMotion', () {
    test('exposes distinct spring presets for micro, snappy, sharedElement, gesture, and grid', () {
      expect(ImmichMotion.micro.stiffness, greaterThan(ImmichMotion.sharedElement.stiffness));
      expect(ImmichMotion.snappy.damping, greaterThan(0));
      expect(ImmichMotion.gesture.mass, equals(1.0));
      expect(ImmichMotion.grid.stiffness, equals(280.0));

      final sim = ImmichMotion.springSimulation(ImmichMotion.sharedElement, 0.0, 1.0, 2.5);
      expect(sim, isA<SpringSimulation>());
      expect(sim.x(0.0), closeTo(0.0, 0.001));
      expect(sim.x(1.0), closeTo(1.0, 0.05));
    });

    test('rubberBand applies smooth monotonic diminishing resistance capped by maxBoundaryDragRatio', () {
      const dimension = 400.0;
      final small = ImmichMotion.rubberBand(40.0, dimension);
      final large = ImmichMotion.rubberBand(800.0, dimension);
      final negative = ImmichMotion.rubberBand(-80.0, dimension);

      expect(small, greaterThan(0.0));
      expect(small, lessThan(40.0));
      expect(large, greaterThan(small));
      expect(large, lessThanOrEqualTo(dimension * ImmichMotion.maxBoundaryDragRatio));
      expect(negative, lessThan(0.0));
      expect(ImmichMotion.rubberBand(0.0, dimension), 0.0);
    });

    testWidgets('respects MediaQuery disableAnimations for durations, curves, and stagger delays', (tester) async {
      Duration? normalDuration;
      Duration? reducedDuration;
      Curve? normalCurve;
      Curve? reducedCurve;
      Duration? normalStagger;
      Duration? reducedStagger;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: false),
          child: Builder(
            builder: (context) {
              normalDuration = ImmichMotion.duration(context, ImmichMotion.emphasis);
              normalCurve = ImmichMotion.curve(context, ImmichMotion.standard);
              normalStagger = ImmichMotion.staggerDelay(3, context: context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              reducedDuration = ImmichMotion.duration(context, ImmichMotion.emphasis);
              reducedCurve = ImmichMotion.curve(context, ImmichMotion.standard);
              reducedStagger = ImmichMotion.staggerDelay(3, context: context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(normalDuration, ImmichMotion.emphasis);
      expect(reducedDuration, ImmichMotion.reducedFade);
      expect(normalCurve, ImmichMotion.standard);
      expect(reducedCurve, ImmichMotion.opacity);
      expect(normalStagger, const Duration(milliseconds: 72));
      expect(reducedStagger, Duration.zero);
      expect(ImmichMotion.staggerDelay(100), ImmichMotion.staggerMax);
    });
  });
}
