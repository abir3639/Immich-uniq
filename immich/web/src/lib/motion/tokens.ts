export type SpringConfig = {
  readonly stiffness: number;
  readonly damping: number;
  readonly mass: number;
  readonly precision: number;
};

export const MOTION_TOKENS = {
  springs: {
    micro: { stiffness: 520, damping: 34, mass: 0.8, precision: 0.001 },
    snappy: { stiffness: 420, damping: 32, mass: 1, precision: 0.001 },
    sharedElement: { stiffness: 320, damping: 30, mass: 1, precision: 0.001 },
    gesture: { stiffness: 360, damping: 32, mass: 1, precision: 0.001 },
    grid: { stiffness: 280, damping: 28, mass: 1, precision: 0.001 },
  },
  durations: {
    instant: 100,
    fast: 160,
    normal: 220,
    emphasis: 320,
    reducedFade: 100,
  },
  easings: {
    standard: 'cubic-bezier(0.2, 0, 0, 1)',
    decelerate: 'cubic-bezier(0, 0, 0.2, 1)',
    accelerate: 'cubic-bezier(0.4, 0, 1, 1)',
    opacity: 'cubic-bezier(0.25, 0.1, 0.25, 1)',
    springFallback: 'cubic-bezier(0.22, 1, 0.36, 1)',
  },
  gestures: {
    dismissDistancePx: 110,
    dismissVelocityPxPerSec: 650,
    dismissScaleMin: 0.72,
    swipeNavDistanceRatio: 0.22,
    swipeNavVelocityPxPerSec: 450,
    dragLockSlopPx: 8,
    rubberBandFactor: 0.55,
    maxBoundaryDragRatio: 0.35,
    staggerStepMs: 24,
    staggerMaxMs: 180,
  },
  reducedMotion: {
    disableSpatialMotion: true,
    opacityFadeMs: 100,
  },
} as const satisfies {
  springs: Record<string, SpringConfig>;
  durations: Record<string, number>;
  easings: Record<string, string>;
  gestures: Record<string, number>;
  reducedMotion: {
    readonly disableSpatialMotion: boolean;
    readonly opacityFadeMs: number;
  };
};
