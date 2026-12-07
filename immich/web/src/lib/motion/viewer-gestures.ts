import { rubberBand } from '#lib/motion/spring.ts';
import { MOTION_TOKENS } from '#lib/motion/tokens.ts';

export type GestureAxis = 'undecided' | 'vertical-dismiss' | 'horizontal-nav';

export type DismissMovePayload = {
  dx: number;
  dy: number;
  scale: number;
  borderRadius: number;
  backdropOpacity: number;
};

export type DismissEndPayload = DismissMovePayload & {
  vx: number;
  vy: number;
};

export type HorizontalMovePayload = {
  dx: number;
  rawDx: number;
};

export type HorizontalEndPayload = {
  dx: number;
  vx: number;
};

export type ViewerGestureCallbacks = {
  canStartGesture: (target: EventTarget | null) => boolean;
  canGoPrevious: () => boolean;
  canGoNext: () => boolean;
  getViewportSize: () => { width: number; height: number };
  getCurrentOffsets?: () => { dx: number; dy: number };
  onGestureStart?: (axis: Exclude<GestureAxis, 'undecided'>) => void;
  onDismissMove?: (payload: DismissMovePayload) => void;
  onDismissCommit?: (payload: DismissEndPayload) => void;
  onDismissCancel?: (payload: DismissEndPayload) => void;
  onHorizontalMove?: (payload: HorizontalMovePayload) => void;
  onHorizontalCommit?: (direction: 'previous' | 'next', payload: HorizontalEndPayload) => void;
  onHorizontalCancel?: (payload: HorizontalEndPayload) => void;
};

const INTERACTIVE_SELECTOR =
  '[data-overlay-interactive], button, a, input, textarea, select, media-controller, media-control-bar, [data-testid="detail-panel"], #activity-panel, [data-testid="stack-slideshow"]';

const clamp = (value: number, min: number) => Math.min(1, Math.max(min, value));

export const isGestureExcludedTarget = (target: EventTarget | null): boolean => {
  if (!(target instanceof Element)) {
    return false;
  }
  return target.closest(INTERACTIVE_SELECTOR) !== null;
};

export const attachViewerGestures = (node: HTMLElement, callbacks: ViewerGestureCallbacks): (() => void) => {
  const activePointers = new Map<number, { x: number; y: number }>();
  let trackingPointerId: number | null = null;
  let axis: GestureAxis = 'undecided';
  let startX = 0;
  let startY = 0;
  let baseDx = 0;
  let baseDy = 0;
  let lastX = 0;
  let lastY = 0;
  let lastTime = 0;
  let vx = 0;
  let vy = 0;
  let lastDismiss: DismissMovePayload = {
    dx: 0,
    dy: 0,
    scale: 1,
    borderRadius: 0,
    backdropOpacity: 1,
  };
  let lastHorizontal: HorizontalMovePayload = { dx: 0, rawDx: 0 };

  const resetTracking = () => {
    trackingPointerId = null;
    axis = 'undecided';
    baseDx = 0;
    baseDy = 0;
    vx = 0;
    vy = 0;
  };

  const releaseCaptureSafely = (pointerId: number) => {
    try {
      if (node.hasPointerCapture?.(pointerId)) {
        node.releasePointerCapture(pointerId);
      }
    } catch {
      // Ignore if pointer already inactive.
    }
  };

  const computeDismissPayload = (dx: number, rawDy: number, vh: number): DismissMovePayload => {
    const dy = rawDy < 0 ? rubberBand(rawDy, vh, 0.25) : rawDy;
    const progress = clamp(Math.max(0, dy) / Math.max(vh * 0.45, 220), 0);
    const scale = 1 - progress * (1 - MOTION_TOKENS.gestures.dismissScaleMin);
    const borderRadius = progress * 16;
    const backdropOpacity = clamp(1 - progress * 0.85, 0.15);
    return { dx, dy, scale, borderRadius, backdropOpacity };
  };

  const onPointerDown = (event: PointerEvent) => {
    if (event.pointerType === 'mouse' && event.button !== 0) {
      return;
    }
    activePointers.set(event.pointerId, { x: event.clientX, y: event.clientY });

    // Multi-touch (pinch) cancels single-finger pan/dismiss tracking immediately.
    if (activePointers.size > 1) {
      if (trackingPointerId !== null) {
        if (axis === 'vertical-dismiss') {
          callbacks.onDismissCancel?.({ ...lastDismiss, vx: 0, vy: 0 });
        } else if (axis === 'horizontal-nav') {
          callbacks.onHorizontalCancel?.({ dx: lastHorizontal.dx, vx: 0 });
        }
        releaseCaptureSafely(trackingPointerId);
        resetTracking();
      }
      return;
    }

    if (isGestureExcludedTarget(event.target) || !callbacks.canStartGesture(event.target)) {
      return;
    }

    trackingPointerId = event.pointerId;
    axis = 'undecided';
    startX = event.clientX;
    startY = event.clientY;
    const liveOffsets = callbacks.getCurrentOffsets?.();
    baseDx = liveOffsets?.dx ?? 0;
    baseDy = liveOffsets?.dy ?? 0;
    lastX = event.clientX;
    lastY = event.clientY;
    lastTime = event.timeStamp || performance.now();
    vx = 0;
    vy = 0;
  };

  const onPointerMove = (event: PointerEvent) => {
    if (activePointers.has(event.pointerId)) {
      activePointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    }
    if (event.pointerId !== trackingPointerId || activePointers.size > 1) {
      return;
    }

    const now = event.timeStamp || performance.now();
    const dtMs = Math.max(now - lastTime, 4);
    const instVx = ((event.clientX - lastX) / dtMs) * 1000;
    const instVy = ((event.clientY - lastY) / dtMs) * 1000;
    vx = vx * 0.65 + instVx * 0.35;
    vy = vy * 0.65 + instVy * 0.35;
    lastX = event.clientX;
    lastY = event.clientY;
    lastTime = now;

    const deltaX = event.clientX - startX;
    const deltaY = event.clientY - startY;

    if (axis === 'undecided') {
      const distance = Math.hypot(deltaX, deltaY);
      if (distance < MOTION_TOKENS.gestures.dragLockSlopPx) {
        return;
      }

      if (Math.abs(deltaY) > Math.abs(deltaX)) {
        // Yield upward drags unless returning from a mid-flight vertical offset.
        if (deltaY <= 0 && baseDy <= 0) {
          resetTracking();
          return;
        }
        axis = 'vertical-dismiss';
        try {
          node.setPointerCapture?.(event.pointerId);
        } catch {
          // Synthetic events in tests may lack active pointer capture targets.
        }
        callbacks.onGestureStart?.('vertical-dismiss');
      } else {
        axis = 'horizontal-nav';
        try {
          node.setPointerCapture?.(event.pointerId);
        } catch {
          // Synthetic events in tests may lack active pointer capture targets.
        }
        callbacks.onGestureStart?.('horizontal-nav');
      }
    }

    const { width: vw, height: vh } = callbacks.getViewportSize();

    if (axis === 'vertical-dismiss') {
      const payload = computeDismissPayload(deltaX + baseDx, deltaY + baseDy, vh);
      lastDismiss = payload;
      callbacks.onDismissMove?.(payload);
      return;
    }

    if (axis === 'horizontal-nav') {
      const rawDx = deltaX + baseDx;
      const canMove = (rawDx > 0 && callbacks.canGoPrevious()) || (rawDx < 0 && callbacks.canGoNext()) || rawDx === 0;
      const dx = canMove ? rawDx : rubberBand(rawDx, vw);
      lastHorizontal = { dx, rawDx };
      callbacks.onHorizontalMove?.(lastHorizontal);
    }
  };

  const finishTracking = (event: PointerEvent, cancelled: boolean) => {
    activePointers.delete(event.pointerId);
    if (event.pointerId !== trackingPointerId) {
      return;
    }

    const finishedAxis = axis;
    const endVx = vx;
    const endVy = vy;
    releaseCaptureSafely(event.pointerId);
    resetTracking();

    if (finishedAxis === 'vertical-dismiss') {
      const endPayload: DismissEndPayload = { ...lastDismiss, vx: endVx, vy: endVy };
      const pastDistance = lastDismiss.dy >= MOTION_TOKENS.gestures.dismissDistancePx;
      const pastVelocity = endVy >= MOTION_TOKENS.gestures.dismissVelocityPxPerSec && lastDismiss.dy > 24;
      if (!cancelled && (pastDistance || pastVelocity)) {
        callbacks.onDismissCommit?.(endPayload);
      } else {
        callbacks.onDismissCancel?.(endPayload);
      }
      return;
    }

    if (finishedAxis === 'horizontal-nav') {
      const { width: vw } = callbacks.getViewportSize();
      const endPayload: HorizontalEndPayload = { dx: lastHorizontal.dx, vx: endVx };
      const { rawDx } = lastHorizontal;
      const distanceThreshold = vw * MOTION_TOKENS.gestures.swipeNavDistanceRatio;
      const velocityThreshold = MOTION_TOKENS.gestures.swipeNavVelocityPxPerSec;

      const wantsPrev =
        rawDx > 0 &&
        callbacks.canGoPrevious() &&
        (rawDx >= distanceThreshold || (endVx >= velocityThreshold && rawDx > 12));
      const wantsNext =
        rawDx < 0 &&
        callbacks.canGoNext() &&
        (Math.abs(rawDx) >= distanceThreshold || (endVx <= -velocityThreshold && rawDx < -12));

      if (!cancelled && wantsPrev) {
        callbacks.onHorizontalCommit?.('previous', endPayload);
      } else if (!cancelled && wantsNext) {
        callbacks.onHorizontalCommit?.('next', endPayload);
      } else {
        callbacks.onHorizontalCancel?.(endPayload);
      }
    }
  };

  const onPointerUp = (event: PointerEvent) => finishTracking(event, false);
  const onPointerCancel = (event: PointerEvent) => finishTracking(event, true);

  const controller = new AbortController();
  const { signal } = controller;

  node.addEventListener('pointerdown', onPointerDown, { passive: true, signal });
  node.addEventListener('pointermove', onPointerMove, { passive: true, signal });
  node.addEventListener('pointerup', onPointerUp, { passive: true, signal });
  node.addEventListener('pointercancel', onPointerCancel, { passive: true, signal });

  return () => {
    controller.abort();
    activePointers.clear();
    resetTracking();
  };
};
