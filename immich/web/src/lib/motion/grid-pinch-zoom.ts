import { prefersReducedMotion } from '#lib/motion/reduced-motion.svelte.ts';
import { MOTION_TOKENS } from '#lib/motion/tokens.ts';

export type GridDensityPreset = 'compact' | 'comfortable' | 'standard' | 'large';

export const GRID_DENSITY_ORDER: readonly GridDensityPreset[] = ['compact', 'comfortable', 'standard', 'large'];

const STORAGE_KEY = 'immich-grid-density';

export const getLayoutOptionsForDensity = (density: GridDensityPreset, maxMd: boolean) => {
  if (maxMd) {
    switch (density) {
      case 'compact': {
        return { rowHeight: 76, headerHeight: 28 };
      }
      case 'comfortable': {
        return { rowHeight: 92, headerHeight: 30 };
      }
      case 'standard': {
        return { rowHeight: 100, headerHeight: 32 };
      }
      case 'large': {
        return { rowHeight: 136, headerHeight: 38 };
      }
    }
  }

  switch (density) {
    case 'compact': {
      return { rowHeight: 155, headerHeight: 40 };
    }
    case 'comfortable': {
      return { rowHeight: 200, headerHeight: 44 };
    }
    case 'standard': {
      return { rowHeight: 235, headerHeight: 48 };
    }
    case 'large': {
      return { rowHeight: 310, headerHeight: 56 };
    }
  }
};

export const readSavedGridDensity = (): GridDensityPreset => {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (raw && (GRID_DENSITY_ORDER as readonly string[]).includes(raw)) {
      return raw as GridDensityPreset;
    }
  } catch {
    // Ignore storage access errors in private contexts.
  }
  return 'standard';
};

export const saveGridDensity = (density: GridDensityPreset): void => {
  try {
    localStorage.setItem(STORAGE_KEY, density);
  } catch {
    // Ignore storage access errors in private contexts.
  }
};

export const stepGridDensity = (current: GridDensityPreset, delta: -1 | 1): GridDensityPreset => {
  const index = GRID_DENSITY_ORDER.indexOf(current);
  const nextIndex = Math.min(GRID_DENSITY_ORDER.length - 1, Math.max(0, index + delta));
  return GRID_DENSITY_ORDER[nextIndex];
};

export type FocalAssetAnchor = {
  assetId: string;
  offsetFromContainerTop: number;
};

export const findFocalAssetInViewport = (
  container: HTMLElement | undefined,
  focalClientX?: number,
  focalClientY?: number,
): FocalAssetAnchor | null => {
  if (!container) {
    return null;
  }
  const containerRect = container.getBoundingClientRect();
  const targetX = focalClientX ?? containerRect.left + containerRect.width / 2;
  const targetY = focalClientY ?? containerRect.top + containerRect.height * 0.38;

  const tiles = container.querySelectorAll<HTMLElement>('[data-asset-id]');
  let bestId: string | null = null;
  let bestTopOffset = 0;
  let bestDistance = Infinity;

  for (const tile of tiles) {
    const id = tile.dataset.assetId;
    if (!id) {
      continue;
    }
    const rect = tile.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) {
      continue;
    }
    if (rect.bottom < containerRect.top || rect.top > containerRect.bottom) {
      continue;
    }
    const cx = rect.left + rect.width / 2;
    const cy = rect.top + rect.height / 2;
    const dist = Math.hypot(cx - targetX, cy - targetY);
    if (dist >= bestDistance) {
      continue;
    }
    bestDistance = dist;
    bestId = id;
    bestTopOffset = rect.top - containerRect.top;
  }

  return bestId ? { assetId: bestId, offsetFromContainerTop: bestTopOffset } : null;
};

export const captureVisibleTileRects = (container: HTMLElement | undefined, maxTiles = 80): Map<string, DOMRect> => {
  const rects = new Map<string, DOMRect>();
  if (!container || prefersReducedMotion()) {
    return rects;
  }
  const containerRect = container.getBoundingClientRect();
  const minTop = containerRect.top - 120;
  const maxBottom = containerRect.bottom + 120;

  const tiles = container.querySelectorAll<HTMLElement>('[data-asset-id]');
  for (const tile of tiles) {
    if (rects.size >= maxTiles) {
      break;
    }
    const id = tile.dataset.assetId;
    if (!id) {
      continue;
    }
    const rect = tile.getBoundingClientRect();
    if (rect.width > 0 && rect.height > 0 && rect.bottom >= minTop && rect.top <= maxBottom) {
      rects.set(id, rect);
    }
  }
  return rects;
};

export const runVisibleTilesFlip = (container: HTMLElement | undefined, beforeRects: Map<string, DOMRect>): void => {
  if (!container || beforeRects.size === 0 || prefersReducedMotion()) {
    return;
  }
  const tiles = container.querySelectorAll<HTMLElement>('[data-asset-id]');
  for (const tile of tiles) {
    const id = tile.dataset.assetId;
    if (!id) {
      continue;
    }
    const before = beforeRects.get(id);
    if (!before) {
      continue;
    }
    const after = tile.getBoundingClientRect();
    if (after.width <= 0 || after.height <= 0) {
      continue;
    }
    const dx = before.left - after.left;
    const dy = before.top - after.top;
    const sx = before.width / after.width;
    const sy = before.height / after.height;
    if (Math.abs(dx) < 1 && Math.abs(dy) < 1 && Math.abs(sx - 1) < 0.01 && Math.abs(sy - 1) < 0.01) {
      continue;
    }
    if (typeof tile.animate === 'function') {
      tile.animate(
        [
          {
            transform: `translate3d(${dx}px, ${dy}px, 0) scale(${sx}, ${sy})`,
            transformOrigin: 'top left',
          },
          {
            transform: 'translate3d(0, 0, 0) scale(1, 1)',
            transformOrigin: 'top left',
          },
        ],
        {
          duration: MOTION_TOKENS.durations.normal,
          easing: MOTION_TOKENS.easings.springFallback,
        },
      );
    }
  }
};

export type GridPinchZoomOptions = {
  getContentElement: () => HTMLElement | undefined;
  isDisabled?: () => boolean;
  onStepDensity: (delta: -1 | 1, focalX: number, focalY: number) => void;
};

export const attachGridPinchZoom = (container: HTMLElement, options: GridPinchZoomOptions): (() => void) => {
  const pointers = new Map<number, { x: number; y: number }>();
  let baseDistance = 0;
  let wheelAccumulator = 0;
  let wheelTimer: ReturnType<typeof setTimeout> | undefined;

  const resetPreviewTransform = () => {
    const content = options.getContentElement();
    if (content) {
      content.style.removeProperty('transform');
      content.style.removeProperty('transform-origin');
    }
    baseDistance = 0;
  };

  const getPinchMetrics = () => {
    const values = [...pointers.values()];
    if (values.length < 2) {
      return null;
    }
    const [a, b] = values;
    return {
      distance: Math.hypot(b.x - a.x, b.y - a.y),
      midX: (a.x + b.x) / 2,
      midY: (a.y + b.y) / 2,
    };
  };

  const onPointerDown = (event: PointerEvent) => {
    if (event.pointerType !== 'touch' || options.isDisabled?.()) {
      return;
    }
    pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointers.size === 2) {
      const metrics = getPinchMetrics();
      if (metrics && metrics.distance > 0) {
        baseDistance = metrics.distance;
      }
    }
  };

  const onPointerMove = (event: PointerEvent) => {
    if (!pointers.has(event.pointerId)) {
      return;
    }
    pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointers.size < 2 || baseDistance <= 0 || options.isDisabled?.()) {
      return;
    }
    const metrics = getPinchMetrics();
    if (!metrics) {
      return;
    }
    const ratio = metrics.distance / baseDistance;
    const dampedScale = 1 + (ratio - 1) * 0.45;
    const content = options.getContentElement();
    if (content && !prefersReducedMotion()) {
      const containerRect = container.getBoundingClientRect();
      content.style.transformOrigin = `${metrics.midX - containerRect.left}px ${container.scrollTop + (metrics.midY - containerRect.top)}px`;
      content.style.transform = `scale(${Math.min(1.22, Math.max(0.82, dampedScale))})`;
    }

    if (ratio >= 1.22) {
      resetPreviewTransform();
      baseDistance = metrics.distance;
      options.onStepDensity(1, metrics.midX, metrics.midY);
    } else if (ratio <= 0.8) {
      resetPreviewTransform();
      baseDistance = metrics.distance;
      options.onStepDensity(-1, metrics.midX, metrics.midY);
    }
  };

  const onPointerEnd = (event: PointerEvent) => {
    pointers.delete(event.pointerId);
    if (pointers.size < 2) {
      resetPreviewTransform();
    }
  };

  const onWheel = (event: WheelEvent) => {
    if (!(event.ctrlKey || event.metaKey) || options.isDisabled?.()) {
      return;
    }
    event.preventDefault();
    wheelAccumulator += -event.deltaY;
    if (wheelTimer !== undefined) {
      clearTimeout(wheelTimer);
    }
    wheelTimer = setTimeout(() => {
      wheelAccumulator = 0;
    }, 240);

    if (wheelAccumulator >= 75) {
      wheelAccumulator = 0;
      options.onStepDensity(1, event.clientX, event.clientY);
    } else if (wheelAccumulator <= -75) {
      wheelAccumulator = 0;
      options.onStepDensity(-1, event.clientX, event.clientY);
    }
  };

  const controller = new AbortController();
  const { signal } = controller;
  container.addEventListener('pointerdown', onPointerDown, { passive: true, signal });
  container.addEventListener('pointermove', onPointerMove, { passive: true, signal });
  container.addEventListener('pointerup', onPointerEnd, { passive: true, signal });
  container.addEventListener('pointercancel', onPointerEnd, { passive: true, signal });
  container.addEventListener('wheel', onWheel, { passive: false, signal });

  return () => {
    controller.abort();
    if (wheelTimer !== undefined) {
      clearTimeout(wheelTimer);
    }
    resetPreviewTransform();
    pointers.clear();
  };
};
