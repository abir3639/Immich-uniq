import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// Centralized Apple Photos-inspired motion tokens, spring physics, and
/// reduced-motion utilities shared across Immich UI and feature widgets.
abstract final class ImmichMotion {
  // --- Spring Physics ---
  static const SpringDescription micro = SpringDescription(mass: 0.8, stiffness: 520.0, damping: 34.0);
  static const SpringDescription snappy = SpringDescription(mass: 1.0, stiffness: 420.0, damping: 32.0);
  static const SpringDescription sharedElement = SpringDescription(mass: 1.0, stiffness: 320.0, damping: 30.0);
  static const SpringDescription gesture = SpringDescription(mass: 1.0, stiffness: 360.0, damping: 32.0);
  static const SpringDescription grid = SpringDescription(mass: 1.0, stiffness: 280.0, damping: 28.0);

  // --- Durations ---
  static const Duration instant = Duration(milliseconds: 100);
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration emphasis = Duration(milliseconds: 320);
  static const Duration reducedFade = Duration(milliseconds: 100);

  // --- Curves ---
  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve decelerate = Cubic(0.0, 0.0, 0.2, 1.0);
  static const Curve accelerate = Cubic(0.4, 0.0, 1.0, 1.0);
  static const Curve opacity = Curves.easeOut;

  // --- Gesture & Layout Thresholds ---
  static const double dismissDistance = 96.0;
  static const double dismissVelocity = 650.0;
  static const double dismissMinScale = 0.72;
  static const double swipeVelocityThreshold = 450.0;
  static const double rubberBandFactor = 0.55;
  static const double maxBoundaryDragRatio = 0.35;
  static const Duration staggerStep = Duration(milliseconds: 24);
  static const Duration staggerMax = Duration(milliseconds: 180);

  /// Smooth asymptotic rubber-band resistance matching iOS overscroll curves.
  static double rubberBand(double offset, double dimension, {double coefficient = rubberBandFactor}) {
    if (dimension <= 0 || offset == 0) {
      return 0.0;
    }
    final absOffset = offset.abs();
    final resisted = (1.0 - (1.0 / ((absOffset * coefficient / dimension) + 1.0))) * dimension;
    return math.min(resisted, dimension * maxBoundaryDragRatio) * offset.sign;
  }

  /// Returns true when the platform prefers reduced animations.
  static bool isReducedMotion(BuildContext context) {
    return MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  /// Returns [normalDuration] normally, or [reduced] when reduced motion is enabled.
  static Duration duration(
    BuildContext context,
    Duration normalDuration, {
    Duration reduced = reducedFade,
  }) {
    return isReducedMotion(context) ? reduced : normalDuration;
  }

  /// Returns [normalCurve] normally, or [opacity] when reduced motion is enabled.
  static Curve curve(BuildContext context, Curve normalCurve) {
    return isReducedMotion(context) ? opacity : normalCurve;
  }

  /// Bounded stagger delay for visible item choreography; zero under reduced motion.
  static Duration staggerDelay(int index, {BuildContext? context}) {
    if (index <= 0 || (context != null && isReducedMotion(context))) {
      return Duration.zero;
    }
    final ms = math.min(index * staggerStep.inMilliseconds, staggerMax.inMilliseconds);
    return Duration(milliseconds: ms);
  }

  /// Convenience factory for a critically/near-critically damped spring simulation.
  static SpringSimulation springSimulation(
    SpringDescription description,
    double start,
    double end,
    double velocity, {
    Tolerance tolerance = const Tolerance(distance: 0.001, velocity: 0.005),
  }) {
    return SpringSimulation(description, start, end, velocity, tolerance: tolerance);
  }
}
