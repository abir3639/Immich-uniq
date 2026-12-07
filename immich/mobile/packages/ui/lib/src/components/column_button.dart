import 'dart:async';
import 'dart:core';

import 'package:flutter/material.dart';
import 'package:immich_ui/src/constants.dart';
import 'package:immich_ui/src/internal.dart';
import 'package:immich_ui/src/motion.dart';

class ImmichColumnButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final FutureOr<void> Function() onPressed;
  final FutureOr<void> Function()? onLongPress;
  final bool disabled;
  final bool? loading;

  const ImmichColumnButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.disabled = false,
    this.loading,
  });

  @override
  State<ImmichColumnButton> createState() => _ImmichColumnButtonState();
}

class _ImmichColumnButtonState extends State<ImmichColumnButton> {
  bool _running = false;
  bool _pressed = false;
  bool get _isLoading => widget.loading ?? _running;
  bool get _isDisabled => widget.disabled || _isLoading;

  Future<void> _runAction(FutureOr<void> Function() action) async {
    if (_running) {
      return;
    }

    setState(() => _running = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  VoidCallback? get _onPressed => _isDisabled ? null : () => _runAction(widget.onPressed);

  VoidCallback? get _onLongPress =>
      _isDisabled || widget.onLongPress == null ? null : () => _runAction(widget.onLongPress!);

  @override
  Widget build(BuildContext context) {
    final foreground = context.colorOverride ?? Theme.of(context).colorScheme.onSurface;

    return Listener(
      onPointerDown: _isDisabled ? null : (_) => setState(() => _pressed = true),
      onPointerUp: (_) {
        if (_pressed) {
          setState(() => _pressed = false);
        }
      },
      onPointerCancel: (_) {
        if (_pressed) {
          setState(() => _pressed = false);
        }
      },
      child: AnimatedScale(
        scale: _pressed && !ImmichMotion.isReducedMotion(context) ? 0.94 : 1.0,
        duration: ImmichMotion.duration(context, const Duration(milliseconds: 80), reduced: Duration.zero),
        curve: ImmichMotion.decelerate,
        child: TextButton(
          onPressed: _onPressed,
          onLongPress: _onLongPress,
          style: TextButton.styleFrom(
            foregroundColor: foreground,
            padding: const .symmetric(horizontal: ImmichSpacing.sm, vertical: ImmichSpacing.md),
            tapTargetSize: .shrinkWrap,
            shape: const RoundedRectangleBorder(borderRadius: .all(.circular(ImmichRadius.xl))),
          ),
          child: ConstrainedBox(
            constraints: const .new(maxWidth: 90),
            child: Column(
              mainAxisSize: .min,
              children: [
                AnimatedSwitcher(
                  duration: ImmichMotion.duration(context, ImmichMotion.fast),
                  child: _isLoading
                      ? const SizedBox.square(
                          key: ValueKey('loading'),
                          dimension: ImmichIconSize.md,
                          child: CircularProgressIndicator(strokeWidth: ImmichBorderWidth.lg),
                        )
                      : Icon(widget.icon, key: ValueKey(widget.icon), size: ImmichIconSize.md),
                ),
                const SizedBox(height: ImmichSpacing.sm),
                Text(
                  widget.label,
                  maxLines: 2,
                  textAlign: .center,
                  overflow: .ellipsis,
                  style: const .new(fontSize: ImmichTextSize.body, fontWeight: .w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
