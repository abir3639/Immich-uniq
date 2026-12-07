import { MOTION_TOKENS } from '#lib/motion/tokens.ts';
import { mediaQueryManager } from '#lib/stores/media-query-manager.svelte.ts';
import { cubicOut } from 'svelte/easing';
import type { FlyParams, ScaleParams } from 'svelte/transition';

/** Imperative check safe inside event handlers, rAF loops, and pure TypeScript modules. */
export const prefersReducedMotion = (): boolean => {
  return Boolean(globalThis.matchMedia?.('(prefers-reduced-motion: reduce)').matches);
};

/** Reactive Svelte 5 getter backed by `mediaQueryManager.reducedMotion`. */
export const isReducedMotion = (): boolean => {
  return mediaQueryManager.reducedMotion;
};

/** Returns `normalMs` unless reduced motion is active, in which case `fallbackMs` is returned. */
export const motionDuration = (normalMs: number, fallbackMs: number = MOTION_TOKENS.durations.reducedFade): number => {
  return isReducedMotion() ? fallbackMs : normalMs;
};

/** Strips spatial `x`/`y` translation and shortens duration when reduced motion is enabled. */
export const safeFlyParams = (params: FlyParams): FlyParams => {
  if (!isReducedMotion()) {
    return params;
  }
  return {
    duration: MOTION_TOKENS.durations.reducedFade,
    x: 0,
    y: 0,
    opacity: params.opacity ?? 0,
    easing: cubicOut,
  };
};

/** Collapses scale distortion under reduced motion while preserving smooth short opacity fade. */
export const safeScaleParams = (params: ScaleParams): ScaleParams => {
  if (!isReducedMotion()) {
    return params;
  }
  return {
    duration: MOTION_TOKENS.durations.reducedFade,
    start: 1,
    opacity: params.opacity ?? 0,
    easing: cubicOut,
  };
};

/** Bounded stagger delay (ms) for visible card/item choreography; 0 under reduced motion. */
export const motionStaggerDelay = (index: number): number => {
  if (index <= 0 || isReducedMotion()) {
    return 0;
  }
  return Math.min(index * MOTION_TOKENS.gestures.staggerStepMs, MOTION_TOKENS.gestures.staggerMaxMs);
};
