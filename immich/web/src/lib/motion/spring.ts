import { prefersReducedMotion } from '#lib/motion/reduced-motion.svelte.ts';
import { MOTION_TOKENS, type SpringConfig } from '#lib/motion/tokens.ts';

export type SpringState = {
  value: number;
  velocity: number;
  done: boolean;
};

/*
Advances a 1D damped harmonic oscillator using RK4 integration so 60Hz, 120Hz,
and 240Hz frame intervals produce consistent, stable physics.
*/
export const stepSpring = (
  value: number,
  target: number,
  velocity: number,
  dtSeconds: number,
  config: SpringConfig,
): SpringState => {
  const dt = Math.min(Math.max(dtSeconds, 0), 0.032);
  if (dt === 0) {
    const settled = Math.abs(target - value) <= config.precision && Math.abs(velocity) <= config.precision;
    return { value, velocity, done: settled };
  }

  const { stiffness: k, damping: c, mass: m, precision } = config;
  const accel = (x: number, v: number) => (-k * (x - target) - c * v) / m;

  const k1x = velocity;
  const k1v = accel(value, velocity);

  const k2x = velocity + 0.5 * dt * k1v;
  const k2v = accel(value + 0.5 * dt * k1x, k2x);

  const k3x = velocity + 0.5 * dt * k2v;
  const k3v = accel(value + 0.5 * dt * k2x, k3x);

  const k4x = velocity + dt * k3v;
  const k4v = accel(value + dt * k3x, k4x);

  const nextValue = value + (dt / 6) * (k1x + 2 * k2x + 2 * k3x + k4x);
  const nextVelocity = velocity + (dt / 6) * (k1v + 2 * k2v + 2 * k3v + k4v);

  if (Math.abs(target - nextValue) <= precision && Math.abs(nextVelocity) <= precision) {
    return { value: target, velocity: 0, done: true };
  }

  return { value: nextValue, velocity: nextVelocity, done: false };
};

// Apple-style asymptotic rubber-band resistance for overscroll/library boundaries.
export const rubberBand = (
  offset: number,
  dimension: number,
  coefficient: number = MOTION_TOKENS.gestures.rubberBandFactor,
): number => {
  if (dimension <= 0 || offset === 0) {
    return 0;
  }
  const sign = offset < 0 ? -1 : 1;
  const absOffset = Math.abs(offset);
  const resisted = (1 - 1 / ((absOffset * coefficient) / dimension + 1)) * dimension;
  const maxDrag = dimension * MOTION_TOKENS.gestures.maxBoundaryDragRatio;
  return Math.min(resisted, maxDrag) * sign;
};

export type SpringAnimatorOptions = {
  initialValue?: number;
  config?: SpringConfig;
  onUpdate: (value: number, velocity: number) => void;
  onComplete?: (value: number) => void;
  respectReducedMotion?: boolean;
};

export type SpringAnimator = {
  readonly value: number;
  readonly target: number;
  readonly velocity: number;
  readonly isRunning: boolean;
  setTarget: (nextTarget: number, initialVelocity?: number) => void;
  snap: (nextValue: number) => void;
  stop: () => void;
  setConfig: (nextConfig: SpringConfig) => void;
};

/*
Interruptible requestAnimationFrame-backed 1D spring animator.
Supports mid-flight target changes, velocity inheritance, and clean disposal.
*/
export const createSpringAnimator = (options: SpringAnimatorOptions): SpringAnimator => {
  let config = options.config ?? MOTION_TOKENS.springs.sharedElement;
  let currentValue = options.initialValue ?? 0;
  let currentTarget = currentValue;
  let currentVelocity = 0;
  let frameId: number | null = null;
  let lastTimestamp: number | null = null;
  const respectReducedMotion = options.respectReducedMotion ?? true;

  const stop = () => {
    if (frameId !== null) {
      cancelAnimationFrame(frameId);
      frameId = null;
    }
    lastTimestamp = null;
  };

  const snap = (nextValue: number) => {
    stop();
    currentValue = nextValue;
    currentTarget = nextValue;
    currentVelocity = 0;
    options.onUpdate(currentValue, 0);
    options.onComplete?.(currentValue);
  };

  const tick = (timestamp: number) => {
    const dt = lastTimestamp === null ? 1 / 60 : Math.min((timestamp - lastTimestamp) / 1000, 0.032);
    lastTimestamp = timestamp;

    const next = stepSpring(currentValue, currentTarget, currentVelocity, dt, config);
    currentValue = next.value;
    currentVelocity = next.velocity;
    options.onUpdate(currentValue, currentVelocity);

    if (next.done) {
      frameId = null;
      lastTimestamp = null;
      options.onComplete?.(currentValue);
      return;
    }

    frameId = requestAnimationFrame(tick);
  };

  const setTarget = (nextTarget: number, initialVelocity?: number) => {
    currentTarget = nextTarget;
    if (initialVelocity !== undefined) {
      currentVelocity = initialVelocity;
    }

    if (respectReducedMotion && prefersReducedMotion()) {
      snap(nextTarget);
      return;
    }

    if (Math.abs(currentTarget - currentValue) <= config.precision && Math.abs(currentVelocity) <= config.precision) {
      snap(nextTarget);
      return;
    }

    if (frameId === null) {
      lastTimestamp = null;
      frameId = requestAnimationFrame(tick);
    }
  };

  return {
    get value() {
      return currentValue;
    },
    get target() {
      return currentTarget;
    },
    get velocity() {
      return currentVelocity;
    },
    get isRunning() {
      return frameId !== null;
    },
    setTarget,
    snap,
    stop,
    setConfig(nextConfig: SpringConfig) {
      config = nextConfig;
    },
  };
};
