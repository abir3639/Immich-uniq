import { assetViewerManager } from '#lib/managers/asset-viewer-manager.svelte.ts';
import { MOTION_TOKENS, createSpringAnimator, prefersReducedMotion, type SpringAnimator } from '#lib/motion/index.ts';
import { createZoomImageWheel } from '@zoom-image/core';
import { untrack } from 'svelte';

// Minimal touch shape — avoids importing DOM TouchEvent which isn't available in all TS targets.
type TouchEventLike = {
  touches: Iterable<{ clientX: number; clientY: number }> & { length: number };
  targetTouches: ArrayLike<unknown>;
};
const asTouchEvent = (event: Event) => event as unknown as TouchEventLike;

export const zoomImageAction = (options?: { zoomTarget?: HTMLElement }) => (node: HTMLElement) => {
  const zoomInstance = createZoomImageWheel(node, {
    maxZoom: 10,
    maxWheelDelta: 60,
    wheelZoomRatio: 0.0025,
    pinchZoomRatio: 0.01,
    initialState: untrack(() => assetViewerManager.zoomState),
    zoomTarget: options?.zoomTarget,
  });

  const controller = new AbortController();
  const { signal } = controller;

  const SYNTHETIC_MOMENTUM_POINTER_ID = 999_999;
  let momentumAnimator: SpringAnimator | null = null;
  let panPointerId: number | null = null;
  let lastPanX = 0;
  let lastPanY = 0;
  let lastPanTime = 0;
  let panVx = 0;
  let panVy = 0;

  const stopSyntheticPointer = () => {
    if (panPointerId === SYNTHETIC_MOMENTUM_POINTER_ID) {
      node.dispatchEvent(
        new PointerEvent('pointerup', {
          bubbles: true,
          pointerId: SYNTHETIC_MOMENTUM_POINTER_ID,
          clientX: lastPanX,
          clientY: lastPanY,
        }),
      );
      panPointerId = null;
    }
  };

  const cancelMomentum = () => {
    momentumAnimator?.stop();
    momentumAnimator = null;
    stopSyntheticPointer();
  };

  node.addEventListener(
    'pointerdown',
    (event) => {
      if (event.pointerId === SYNTHETIC_MOMENTUM_POINTER_ID) {
        return;
      }
      assetViewerManager.cancelZoomAnimation();
      cancelMomentum();
      if (event.pointerType === 'touch' || event.button === 0) {
        panPointerId = event.pointerId;
        lastPanX = event.clientX;
        lastPanY = event.clientY;
        lastPanTime = event.timeStamp || performance.now();
        panVx = 0;
        panVy = 0;
      }
    },
    { capture: true, signal },
  );

  node.addEventListener(
    'pointermove',
    (event) => {
      if (
        event.pointerId === SYNTHETIC_MOMENTUM_POINTER_ID ||
        event.pointerId !== panPointerId ||
        assetViewerManager.zoom <= 1.01
      ) {
        return;
      }
      const now = event.timeStamp || performance.now();
      const dtMs = Math.max(now - lastTimeOr(lastPanTime, now), 4);
      panVx = panVx * 0.65 + ((event.clientX - lastPanX) / dtMs) * 1000 * 0.35;
      panVy = panVy * 0.65 + ((event.clientY - lastPanY) / dtMs) * 1000 * 0.35;
      lastPanX = event.clientX;
      lastPanY = event.clientY;
      lastPanTime = now;
    },
    { capture: true, signal },
  );

  const lastTimeOr = (prev: number, now: number) => (prev > 0 ? prev : now);

  const onPanUp = (event: PointerEvent) => {
    if (event.pointerId === SYNTHETIC_MOMENTUM_POINTER_ID || event.pointerId !== panPointerId) {
      return;
    }
    panPointerId = null;
    const speed = Math.hypot(panVx, panVy);
    const current = zoomInstance.getState();
    if (prefersReducedMotion() || current.currentZoom <= 1.01 || speed < 220) {
      return;
    }

    const startClientX = event.clientX;
    const startClientY = event.clientY;
    const deltaX = panVx * 0.14;
    const deltaY = panVy * 0.14;
    if (Math.hypot(deltaX, deltaY) < 4) {
      return;
    }

    node.dispatchEvent(
      new PointerEvent('pointerdown', {
        bubbles: true,
        pointerId: SYNTHETIC_MOMENTUM_POINTER_ID,
        clientX: startClientX,
        clientY: startClientY,
      }),
    );

    const animator = createSpringAnimator({
      initialValue: 0,
      config: MOTION_TOKENS.springs.gesture,
      onUpdate: (t) => {
        const cx = startClientX + deltaX * t;
        const cy = startClientY + deltaY * t;
        lastPanX = cx;
        lastPanY = cy;
        node.dispatchEvent(
          new PointerEvent('pointermove', {
            bubbles: true,
            pointerId: SYNTHETIC_MOMENTUM_POINTER_ID,
            clientX: cx,
            clientY: cy,
          }),
        );
      },
      onComplete: () => {
        if (momentumAnimator === animator) {
          momentumAnimator = null;
        }
        node.dispatchEvent(
          new PointerEvent('pointerup', {
            bubbles: true,
            pointerId: SYNTHETIC_MOMENTUM_POINTER_ID,
            clientX: lastPanX,
            clientY: lastPanY,
          }),
        );
      },
    });
    momentumAnimator = animator;
    animator.setTarget(1);
  };

  node.addEventListener('pointerup', onPanUp, { capture: true, signal });
  node.addEventListener('pointercancel', onPanUp, { capture: true, signal });

  // Intercept events in capture phase to prevent zoom-image from seeing interactions on
  // overlay elements (e.g. OCR text boxes), preserving browser defaults like text selection.
  const isOverlayEvent = (event: Event) => !!(event.target as HTMLElement).closest('[data-overlay-interactive]');
  const isOverlayAtPoint = (x: number, y: number) =>
    !!document.elementFromPoint(x, y)?.closest('[data-overlay-interactive]');

  // Pointer event interception: track pointers that start on overlays and intercept the entire gesture.
  const overlayPointers = new Set<number>();
  const interceptedPointers = new Set<number>();
  const interceptOverlayPointerDown = (event: PointerEvent) => {
    if (isOverlayEvent(event) || isOverlayAtPoint(event.clientX, event.clientY)) {
      overlayPointers.add(event.pointerId);
      interceptedPointers.add(event.pointerId);
      event.stopPropagation();
    } else if (overlayPointers.size > 0) {
      // Split gesture (e.g. pinch with one finger on overlay) — intercept entirely.
      interceptedPointers.add(event.pointerId);
      event.stopPropagation();
    }
  };
  const interceptOverlayPointerEvent = (event: PointerEvent) => {
    if (interceptedPointers.has(event.pointerId)) {
      event.stopPropagation();
    }
  };
  const interceptOverlayPointerEnd = (event: PointerEvent) => {
    overlayPointers.delete(event.pointerId);
    if (interceptedPointers.delete(event.pointerId)) {
      event.stopPropagation();
    }
  };
  node.addEventListener('pointerdown', interceptOverlayPointerDown, { capture: true, signal });
  node.addEventListener('pointermove', interceptOverlayPointerEvent, { capture: true, signal });
  node.addEventListener('pointerup', interceptOverlayPointerEnd, { capture: true, signal });
  node.addEventListener('pointerleave', interceptOverlayPointerEnd, { capture: true, signal });

  // Touch event interception for overlay touches or split gestures (pinch across container boundary).
  // Once intercepted, stays intercepted until all fingers are lifted.
  let touchGestureIntercepted = false;
  const interceptOverlayTouchEvent = (event: Event) => {
    if (touchGestureIntercepted) {
      event.stopPropagation();
      return;
    }
    const { touches, targetTouches } = asTouchEvent(event);
    if (touches && targetTouches) {
      if (touches.length > targetTouches.length) {
        touchGestureIntercepted = true;
        event.stopPropagation();
        return;
      }
      for (const touch of touches) {
        if (isOverlayAtPoint(touch.clientX, touch.clientY)) {
          touchGestureIntercepted = true;
          event.stopPropagation();
          return;
        }
      }
    } else if (isOverlayEvent(event)) {
      event.stopPropagation();
    }
  };
  const resetTouchGesture = (event: Event) => {
    const { touches } = asTouchEvent(event);
    if (touches.length === 0) {
      touchGestureIntercepted = false;
    }
  };
  node.addEventListener('touchstart', interceptOverlayTouchEvent, { capture: true, signal });
  node.addEventListener('touchmove', interceptOverlayTouchEvent, { capture: true, signal });
  node.addEventListener('touchend', resetTouchGesture, { capture: true, signal });

  // Wheel and dblclick interception on overlay elements.
  // Dblclick also intercepted for all touch double-taps (Safari fires synthetic dblclick
  // on double-tap, which conflicts with zoom-image's touch zoom handler).
  let lastPointerWasTouch = false;
  node.addEventListener('pointerdown', (event) => (lastPointerWasTouch = event.pointerType === 'touch'), {
    capture: true,
    signal,
  });
  node.addEventListener(
    'wheel',
    (event) => {
      if (isOverlayEvent(event)) {
        event.stopPropagation();
      }
    },
    { capture: true, signal },
  );
  node.addEventListener(
    'dblclick',
    (event) => {
      if (lastPointerWasTouch || isOverlayEvent(event)) {
        event.stopImmediatePropagation();
      }
    },
    { capture: true, signal },
  );

  node.style.overflow = 'visible';
  node.style.touchAction = 'none';

  const applyFocalZoomStep = (targetZoom: number, focalX: number, focalY: number) => {
    const containerRect = node.getBoundingClientRect();
    const clientX = containerRect.left + focalX;
    const clientY = containerRect.top + focalY;
    // Step with ctrlKey=true so @zoom-image/core uses pinchZoomRatio (0.01 per deltaY)
    // and updates internal pan position cleanly around (focalX, focalY).
    for (let step = 0; step < 12; step++) {
      const currentZoom = zoomInstance.getState().currentZoom;
      if (Math.abs(targetZoom - currentZoom) < 0.002) {
        break;
      }
      const rawDeltaY = (1 - targetZoom / currentZoom) / 0.01;
      const clampedDeltaY = Math.max(-60, Math.min(60, rawDeltaY));
      node.dispatchEvent(
        new WheelEvent('wheel', {
          bubbles: true,
          cancelable: true,
          ctrlKey: true,
          clientX,
          clientY,
          deltaY: clampedDeltaY,
        }),
      );
      if (Math.abs(rawDeltaY) <= 60) {
        break;
      }
    }
  };

  const unsubscribes = untrack(() => [
    assetViewerManager.on({
      ZoomChange: (state) => zoomInstance.setState(state),
      FocalZoomStep: ({ targetZoom, focalX, focalY }) => applyFocalZoomStep(targetZoom, focalX, focalY),
    }),
    zoomInstance.subscribe(({ state }) => assetViewerManager.onZoomChange(state)),
  ]);

  return () => {
    cancelMomentum();
    controller.abort();
    for (const unsubscribe of unsubscribes) {
      unsubscribe();
    }
    zoomInstance.cleanup();
  };
};
