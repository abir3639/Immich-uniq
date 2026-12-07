import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/providers/infrastructure/settings.provider.dart';
import 'package:immich_ui/immich_ui.dart';

/// Mapping of pinch to zoom on the timeline grid to the number of columns displayed. Directly drives the `timelineTilesPerRow` setting
class TimelinePinchZoom extends ConsumerStatefulWidget {
  const TimelinePinchZoom({super.key, required this.onColumnCountWillChange, required this.child});

  /// Callback when a column count change is expected
  ///
  /// This is called immediately before the new count is written to the setting, while the gesture is still actively resolving
  final VoidCallback onColumnCountWillChange;

  final Widget child;

  @override
  ConsumerState createState() => _TimelinePinchZoomState();
}

class _TimelinePinchZoomState extends ConsumerState<TimelinePinchZoom> with SingleTickerProviderStateMixin {
  int _perRow = 4;
  double _scaleFactor = 3.0;
  double _baseScaleFactor = 3.0;
  double _liveScale = 1.0;
  Alignment _focalAlignment = Alignment.center;
  late final AnimationController _settleController;
  Animation<double>? _settleAnimation;

  @override
  void initState() {
    super.initState();

    _perRow = ref.read(appConfigProvider.select((config) => config.timeline.tilesPerRow));
    _scaleFactor = 7.0 - _perRow;
    _baseScaleFactor = _scaleFactor;
    _settleController = AnimationController(vsync: this, lowerBound: 0.5, upperBound: 1.5, value: 1.0)
      ..addListener(() {
        final anim = _settleAnimation;
        if (mounted && anim != null) {
          setState(() => _liveScale = anim.value);
        }
      });
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  void _settlePreviewScale() {
    if (ImmichMotion.isReducedMotion(context) || (_liveScale - 1.0).abs() < 0.002) {
      setState(() => _liveScale = 1.0);
      return;
    }
    _settleAnimation = Tween<double>(begin: _liveScale, end: 1.0).animate(_settleController);
    _settleController.value = 0.0;
    unawaited(_settleController.animateWith(ImmichMotion.springSimulation(ImmichMotion.grid, 0.0, 1.0, 0.0)));
  }

  @override
  Widget build(BuildContext context) {
    final content = Transform.scale(
      scale: _liveScale,
      alignment: _focalAlignment,
      child: widget.child,
    );

    return RawGestureDetector(
      gestures: {
        _CustomScaleGestureRecognizer: GestureRecognizerFactoryWithHandlers<_CustomScaleGestureRecognizer>(
          () => _CustomScaleGestureRecognizer(),
          (_CustomScaleGestureRecognizer scale) {
            scale.onStart = (details) {
              _settleController.stop();
              _baseScaleFactor = _scaleFactor;
              final box = context.findRenderObject() as RenderBox?;
              if (box != null && box.hasSize && box.size.width > 0 && box.size.height > 0) {
                final local = box.globalToLocal(details.focalPoint);
                _focalAlignment = Alignment(
                  ((local.dx / box.size.width) * 2.0 - 1.0).clamp(-1.0, 1.0),
                  ((local.dy / box.size.height) * 2.0 - 1.0).clamp(-1.0, 1.0),
                );
              }
            };

            scale.onUpdate = (details) {
              final newScaleFactor = math.max(math.min(5.0, _baseScaleFactor * details.scale), 1.0);
              final newPerRow = 7 - newScaleFactor.toInt();

              if (!ImmichMotion.isReducedMotion(context)) {
                final dampedPreview = (1.0 + (details.scale - 1.0) * 0.25).clamp(0.86, 1.16);
                if ((dampedPreview - _liveScale).abs() > 0.004) {
                  setState(() => _liveScale = dampedPreview);
                }
              }

              if (newPerRow != _perRow) {
                widget.onColumnCountWillChange();
                unawaited(HapticFeedback.selectionClick());
                setState(() {
                  _scaleFactor = newScaleFactor;
                  _perRow = newPerRow;
                });

                unawaited(ref.read(settingsProvider).write(.timelineTilesPerRow, _perRow));
              }
            };

            scale.onEnd = (_) => _settlePreviewScale();
          },
        ),
      },
      child: content,
    );
  }
}

/// accepts a gesture even though it should reject it (because child won)
class _CustomScaleGestureRecognizer extends ScaleGestureRecognizer {
  @override
  void rejectGesture(int pointer) {
    acceptGesture(pointer);
  }
}
