import {
  attachGridPinchZoom,
  findFocalAssetInViewport,
  getLayoutOptionsForDensity,
  readSavedGridDensity,
  saveGridDensity,
  stepGridDensity,
} from '#lib/motion/grid-pinch-zoom.ts';
import { describe, expect, it, vi } from 'vitest';

describe('grid-pinch-zoom utilities', () => {
  it('computes distinct density row heights and clamps preset stepping', () => {
    expect(getLayoutOptionsForDensity('compact', false).rowHeight).toBeLessThan(
      getLayoutOptionsForDensity('standard', false).rowHeight,
    );
    expect(getLayoutOptionsForDensity('large', false).rowHeight).toBeGreaterThan(
      getLayoutOptionsForDensity('standard', false).rowHeight,
    );

    expect(stepGridDensity('compact', -1)).toBe('compact');
    expect(stepGridDensity('compact', 1)).toBe('comfortable');
    expect(stepGridDensity('large', 1)).toBe('large');

    saveGridDensity('comfortable');
    expect(readSavedGridDensity()).toBe('comfortable');
    localStorage.removeItem('immich-grid-density');
  });

  it('finds focal asset closest to target coordinates and triggers density steps on pinch/ctrl-wheel', () => {
    const container = document.createElement('div');
    Object.defineProperty(container, 'getBoundingClientRect', {
      value: () => ({ left: 0, top: 0, right: 400, bottom: 400, width: 400, height: 400 }),
    });
    const content = document.createElement('div');
    const tile1 = document.createElement('div');
    tile1.dataset.assetId = 'asset-top';
    Object.defineProperty(tile1, 'getBoundingClientRect', {
      value: () => ({ left: 10, top: 10, right: 110, bottom: 110, width: 100, height: 100 }),
    });
    const tile2 = document.createElement('div');
    tile2.dataset.assetId = 'asset-mid';
    Object.defineProperty(tile2, 'getBoundingClientRect', {
      value: () => ({ left: 150, top: 150, right: 250, bottom: 250, width: 100, height: 100 }),
    });
    content.append(tile1, tile2);
    container.append(content);
    document.body.append(container);

    const focal = findFocalAssetInViewport(container, 200, 200);
    expect(focal).toEqual({ assetId: 'asset-mid', offsetFromContainerTop: 150 });

    const onStepDensity = vi.fn();
    const detach = attachGridPinchZoom(container, {
      getContentElement: () => content,
      onStepDensity,
    });

    container.dispatchEvent(
      new WheelEvent('wheel', {
        bubbles: true,
        cancelable: true,
        ctrlKey: true,
        deltaY: -100,
        clientX: 200,
        clientY: 200,
      }),
    );
    expect(onStepDensity).toHaveBeenCalledWith(1, 200, 200);

    container.dispatchEvent(
      new PointerEvent('pointerdown', { pointerId: 1, pointerType: 'touch', clientX: 150, clientY: 200 }),
    );
    container.dispatchEvent(
      new PointerEvent('pointerdown', { pointerId: 2, pointerType: 'touch', clientX: 250, clientY: 200 }),
    );
    container.dispatchEvent(
      new PointerEvent('pointermove', { pointerId: 2, pointerType: 'touch', clientX: 300, clientY: 200 }),
    );
    expect(onStepDensity).toHaveBeenCalledWith(1, 225, 200);

    detach();
    container.remove();
  });
});
