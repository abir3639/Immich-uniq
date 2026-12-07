import { Route } from '#lib/route.ts';
import { factory } from '#test/common/factories.ts';
import { expect, test } from '#test/medium/fixtures.ts';
import type { Page } from '@playwright/test';

const SCRATCH_DIR = 'C:/Users/abdul/.gemini/antigravity/brain/45196dc5-bd62-4e61-a561-9971f083cbe0/scratch';

const startFrameMonitor = async (page: Page) => {
  await page.evaluate(() => {
    const win = globalThis as unknown as {
      __motionMonitor?: {
        deltas: number[];
        cls: number;
        stop: () => void;
      };
    };
    win.__motionMonitor?.stop();

    const deltas: number[] = [];
    let cls = 0;
    let active = true;
    let lastTime = performance.now();
    let rafId = 0;

    let observer: PerformanceObserver | undefined;
    try {
      observer = new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) {
          const shift = entry as PerformanceEntry & { hadRecentInput?: boolean; value?: number };
          if (!shift.hadRecentInput && typeof shift.value === 'number') {
            cls += shift.value;
          }
        }
      });
      observer.observe({ type: 'layout-shift', buffered: false });
    } catch {
      // Layout-shift observer optional in non-Chromium environments.
    }

    const tick = (now: number) => {
      if (!active) {
        return;
      }
      const delta = now - lastTime;
      lastTime = now;
      if (delta > 0 && delta < 250) {
        deltas.push(delta);
      }
      rafId = requestAnimationFrame(tick);
    };
    rafId = requestAnimationFrame(tick);

    win.__motionMonitor = {
      deltas,
      get cls() {
        return cls;
      },
      stop: () => {
        active = false;
        cancelAnimationFrame(rafId);
        observer?.disconnect();
      },
    };
  });
};

const readFrameMonitor = async (page: Page) => {
  return page.evaluate(() => {
    const win = globalThis as unknown as {
      __motionMonitor?: {
        deltas: number[];
        cls: number;
        stop: () => void;
      };
    };
    const monitor = win.__motionMonitor;
    if (!monitor) {
      return { count: 0, p50: 0, p95: 0, cls: 0 };
    }
    monitor.stop();
    const sorted = [...monitor.deltas].sort((a, b) => a - b);
    const p50 = sorted.length > 0 ? sorted[Math.floor(sorted.length * 0.5)] : 0;
    const p95 = sorted.length > 0 ? sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * 0.95))] : 0;
    return { count: sorted.length, p50, p95, cls: monitor.cls };
  });
};

test.describe('motion and fluidity', () => {
  test('shared-element open, mid-flight interrupt/reverse, and close without layout shift', async ({
    page,
    data,
    app,
  }, testInfo) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' });
    const first = factory.asset({ width: 1600, height: 1200, fileCreatedAt: '2025-06-15T12:00:00.000Z' });
    const second = factory.asset({ width: 1200, height: 1800, fileCreatedAt: '2025-06-14T12:00:00.000Z' });
    data.addAssets([first, second]);

    await page.goto(Route.photos());
    await expect(app.timeline.thumbnail(first)).toBeVisible();

    await startFrameMonitor(page);

    // Open photo via shared-element click and immediately reverse mid-flight via Escape.
    await app.timeline.thumbnail(first).click();
    await expect(app.viewer.root).toBeVisible();
    await page.waitForTimeout(80);
    await page.keyboard.press('Escape');
    await expect(app.viewer.root).toBeHidden();
    await expect(app.timeline.thumbnail(first)).toBeVisible();

    // Open again cleanly and wait for settled viewer state.
    await app.timeline.thumbnail(second).click();
    await expect(app.viewer.root).toBeVisible();
    await app.viewer.waitForAsset(second);
    await expect(app.viewer.root.locator('div.fixed.inset-0.-z-2')).toHaveCSS('background-color', 'rgb(0, 0, 0)');
    await page.screenshot({ path: `${SCRATCH_DIR}/web-viewer-open.png` });

    await app.viewer.backButton.click();
    await expect(app.viewer.root).toBeHidden();

    const metrics = await readFrameMonitor(page);
    testInfo.annotations.push({ type: 'raf-metrics', description: JSON.stringify(metrics) });
    console.info('RAF_METRICS', JSON.stringify(metrics));
    expect(metrics.cls).toBeLessThan(0.05);
    expect(metrics.count).toBeGreaterThan(2);
    expect(metrics.p95).toBeLessThan(150);
  });

  test('swipe-to-dismiss cancels on short drag and commits on deep drag preserving scroll', async ({
    page,
    data,
    app,
  }) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' });
    const assets = Array.from({ length: 18 }, (_, index) =>
      factory.asset({
        fileCreatedAt: `2025-05-${String(28 - index).padStart(2, '0')}T12:00:00.000Z`,
      }),
    );
    data.addAssets(assets);

    await page.goto(Route.photos());
    const target = assets[8];
    await app.timeline.thumbnail(target).scrollIntoViewIfNeeded();
    await expect(app.timeline.thumbnail(target)).toBeVisible();

    const scrollBefore = await app.timeline.grid.evaluate((el) => el.scrollTop);
    await app.timeline.thumbnail(target).click();
    await expect(app.viewer.root).toBeVisible();
    await app.viewer.waitForAsset(target);

    const box = (await app.viewer.content.boundingBox())!;
    const centerX = box.x + box.width / 2;
    const centerY = box.y + box.height / 2;

    // Short slow downward drag below dismissal threshold springs back cleanly.
    await page.mouse.move(centerX, centerY);
    await page.mouse.down();
    await page.mouse.move(centerX, centerY + 32, { steps: 6 });
    await page.mouse.up();
    await page.waitForTimeout(260);
    await expect(app.viewer.root).toBeVisible();

    // Deep downward drag exceeds dismissal threshold and returns to gallery.
    await page.mouse.move(centerX, centerY);
    await page.mouse.down();
    await page.mouse.move(centerX, centerY + 240, { steps: 10 });
    await page.mouse.up();
    await expect(app.viewer.root).toBeHidden();

    const scrollAfter = await app.timeline.grid.evaluate((el) => el.scrollTop);
    expect(Math.abs(scrollAfter - scrollBefore)).toBeLessThan(40);
  });

  test('horizontal keyboard navigation, double-click zoom, and grid density scaling', async ({ page, data, app }) => {
    await page.emulateMedia({ reducedMotion: 'no-preference' });
    const landscape = factory.asset({ width: 2400, height: 1400, fileCreatedAt: '2025-06-10T12:00:00.000Z' });
    const portrait = factory.asset({ width: 1200, height: 2000, fileCreatedAt: '2025-06-09T12:00:00.000Z' });
    data.addAssets([landscape, portrait]);

    await page.goto(Route.photos());
    const densityControls = page.getByTestId('grid-density-controls');
    await expect(densityControls).toBeVisible();

    // Step grid density between presets and capture gallery screenshot.
    await densityControls.getByLabel('Increase grid size', { exact: true }).click();
    await expect(densityControls).toContainText('large');
    await page.screenshot({ path: `${SCRATCH_DIR}/web-gallery-large-density.png` });

    await page.keyboard.press('Control+-');
    await expect(densityControls).toContainText('standard');
    await page.keyboard.press('Control+-');
    await expect(densityControls).toContainText('comfortable');

    // Open viewer and navigate across landscape and portrait assets with Arrow keys.
    await app.timeline.thumbnail(landscape).click();
    await app.viewer.waitForAsset(landscape);
    await page.keyboard.press('ArrowRight');
    await app.viewer.waitForAsset(portrait);
    await page.keyboard.press('ArrowLeft');
    await app.viewer.waitForAsset(landscape);

    // Double-click image center to focal-zoom and verify original loads cleanly.
    const imageBox = (await app.viewer.image('preview').boundingBox())!;
    await page.mouse.dblclick(imageBox.x + imageBox.width * 0.65, imageBox.y + imageBox.height * 0.35);
    await expect(app.viewer.image('original')).toHaveAttribute('src', /.+/);
    await page.screenshot({ path: `${SCRATCH_DIR}/web-viewer-zoomed.png` });

    // Second double-click zooms back out cleanly before close.
    await page.mouse.dblclick(imageBox.x + imageBox.width * 0.5, imageBox.y + imageBox.height * 0.5);
    await page.keyboard.press('Escape');
    await expect(app.viewer.root).toBeHidden();
  });

  test('respects prefers-reduced-motion during viewer open and close', async ({ page, data, app }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' });
    const asset = factory.asset({ fileCreatedAt: '2025-06-01T12:00:00.000Z' });
    data.addAssets(asset);

    await page.goto(Route.photos());
    const start = performance.now();
    await app.timeline.thumbnail(asset).click();
    await expect(app.viewer.root).toBeVisible();
    await app.viewer.waitForAsset(asset);
    await page.keyboard.press('Escape');
    await expect(app.viewer.root).toBeHidden();
    const elapsed = performance.now() - start;
    expect(elapsed).toBeLessThan(3000);
  });
});
