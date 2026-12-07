import { createSpringAnimator, rubberBand, stepSpring } from '#lib/motion/spring.ts';
import { MOTION_TOKENS } from '#lib/motion/tokens.ts';
import { describe, expect, it, vi } from 'vitest';

describe('spring physics', () => {
  it('converges to target cleanly with clamped frame dt across 60Hz and 120Hz', () => {
    let state60 = { value: 0, velocity: 0, done: false };
    let state120 = { value: 0, velocity: 0, done: false };

    for (let i = 0; i < 60; i++) {
      state60 = stepSpring(state60.value, 100, state60.velocity, 1 / 60, MOTION_TOKENS.springs.sharedElement);
    }
    for (let i = 0; i < 120; i++) {
      state120 = stepSpring(state120.value, 100, state120.velocity, 1 / 120, MOTION_TOKENS.springs.sharedElement);
    }

    expect(state60.value).toBeCloseTo(100, 1);
    expect(state120.value).toBeCloseTo(100, 1);
    expect(state60.done || state120.done).toBe(true);
  });

  it('caps large delta-time spikes cleanly without diverging', () => {
    const step = stepSpring(0, 100, 0, 2, MOTION_TOKENS.springs.gesture);
    expect(Number.isFinite(step.value)).toBe(true);
    expect(Math.abs(step.value)).toBeLessThan(150);
  });

  it('applies monotonic asymptotic rubber-band resistance capped at maxBoundaryDragRatio', () => {
    const viewport = 500;
    const small = rubberBand(50, viewport);
    const large = rubberBand(1000, viewport);
    const negative = rubberBand(-120, viewport);

    expect(small).toBeGreaterThan(0);
    expect(small).toBeLessThan(50);
    expect(large).toBeGreaterThan(small);
    expect(large).toBeLessThanOrEqual(viewport * MOTION_TOKENS.gestures.maxBoundaryDragRatio);
    expect(negative).toBeLessThan(0);
    expect(rubberBand(0, viewport)).toBe(0);
  });

  it('supports mid-flight reversal and immediate reduced-motion snap in createSpringAnimator', () => {
    vi.stubGlobal('matchMedia', vi.fn().mockReturnValue({ matches: false }));
    const updates: number[] = [];
    const animator = createSpringAnimator({
      initialValue: 0,
      onUpdate: (v) => {
        updates.push(v);
      },
    });

    animator.setTarget(100, 200);
    expect(animator.isRunning).toBe(true);
    animator.setTarget(0);
    expect(animator.target).toBe(0);
    animator.snap(42);
    expect(animator.value).toBe(42);
    expect(animator.isRunning).toBe(false);
    expect(updates.at(-1)).toBe(42);

    vi.stubGlobal('matchMedia', vi.fn().mockReturnValue({ matches: true }));
    const completed: number[] = [];
    const reducedAnimator = createSpringAnimator({
      initialValue: 0,
      onUpdate: () => {},
      onComplete: (v) => {
        completed.push(v);
      },
    });
    reducedAnimator.setTarget(250);
    expect(reducedAnimator.isRunning).toBe(false);
    expect(reducedAnimator.value).toBe(250);
    expect(completed).toEqual([250]);
    vi.unstubAllGlobals();
  });
});
