import { attachViewerGestures } from '#lib/motion/viewer-gestures.ts';
import { describe, expect, it, vi } from 'vitest';

const dispatchPointer = (
  target: HTMLElement,
  type: string,
  init: Partial<PointerEventInit> & { pointerId?: number; clientX?: number; clientY?: number },
) => {
  target.dispatchEvent(
    new PointerEvent(type, {
      bubbles: true,
      pointerId: init.pointerId ?? 1,
      pointerType: init.pointerType ?? 'touch',
      button: 0,
      clientX: init.clientX ?? 0,
      clientY: init.clientY ?? 0,
      ...init,
    }),
  );
};

describe('viewer-gestures controller', () => {
  it('tracks downward swipe-to-dismiss and commits past distance threshold', () => {
    const el = document.createElement('div');
    document.body.append(el);
    const onMove = vi.fn();
    const onCommit = vi.fn();
    const onCancel = vi.fn();

    const detach = attachViewerGestures(el, {
      canStartGesture: () => true,
      canGoPrevious: () => true,
      canGoNext: () => true,
      getViewportSize: () => ({ width: 800, height: 800 }),
      onDismissMove: onMove,
      onDismissCommit: onCommit,
      onDismissCancel: onCancel,
    });

    dispatchPointer(el, 'pointerdown', { clientX: 200, clientY: 100 });
    dispatchPointer(el, 'pointermove', { clientX: 205, clientY: 160 });
    dispatchPointer(el, 'pointermove', { clientX: 210, clientY: 250 });
    dispatchPointer(el, 'pointerup', { clientX: 210, clientY: 250 });

    expect(onMove).toHaveBeenCalled();
    const lastMove = onMove.mock.calls.at(-1)![0];
    expect(lastMove.dy).toBe(150);
    expect(lastMove.scale).toBeLessThan(1);
    expect(lastMove.backdropOpacity).toBeLessThan(1);
    expect(onCommit).toHaveBeenCalledTimes(1);
    expect(onCancel).not.toHaveBeenCalled();

    detach();
    el.remove();
  });

  it('applies rubber-band resistance at horizontal library boundaries and cancels cleanly', () => {
    const el = document.createElement('div');
    document.body.append(el);
    const onHorizontalMove = vi.fn();
    const onHorizontalCommit = vi.fn();
    const onHorizontalCancel = vi.fn();

    const detach = attachViewerGestures(el, {
      canStartGesture: () => true,
      canGoPrevious: () => false,
      canGoNext: () => false,
      getViewportSize: () => ({ width: 400, height: 800 }),
      onHorizontalMove,
      onHorizontalCommit,
      onHorizontalCancel,
    });

    dispatchPointer(el, 'pointerdown', { clientX: 50, clientY: 200 });
    dispatchPointer(el, 'pointermove', { clientX: 250, clientY: 202 });
    dispatchPointer(el, 'pointerup', { clientX: 250, clientY: 202 });

    expect(onHorizontalMove).toHaveBeenCalled();
    const move = onHorizontalMove.mock.calls.at(-1)![0];
    expect(move.rawDx).toBe(200);
    expect(move.dx).toBeGreaterThan(0);
    expect(move.dx).toBeLessThan(200);
    expect(onHorizontalCommit).not.toHaveBeenCalled();
    expect(onHorizontalCancel).toHaveBeenCalledTimes(1);

    detach();
    el.remove();
  });

  it('yields immediately when multi-touch pinch begins', () => {
    const el = document.createElement('div');
    document.body.append(el);
    const onDismissCancel = vi.fn();

    const detach = attachViewerGestures(el, {
      canStartGesture: () => true,
      canGoPrevious: () => true,
      canGoNext: () => true,
      getViewportSize: () => ({ width: 800, height: 800 }),
      onDismissCancel,
    });

    dispatchPointer(el, 'pointerdown', { pointerId: 1, clientX: 200, clientY: 100 });
    dispatchPointer(el, 'pointermove', { pointerId: 1, clientX: 200, clientY: 140 });
    dispatchPointer(el, 'pointerdown', { pointerId: 2, clientX: 300, clientY: 140 });

    expect(onDismissCancel).toHaveBeenCalledTimes(1);

    detach();
    el.remove();
  });
});
