import { runViewTransition, setTemporaryViewTransitionName } from '#lib/motion/view-transitions.ts';
import { describe, expect, it, vi } from 'vitest';

describe('view-transitions utilities', () => {
  it('cleans up duplicate temporary view-transition-names on the previous holder', () => {
    const first = document.createElement('div');
    const second = document.createElement('div');

    const cleanupFirst = setTemporaryViewTransitionName(first, 'album-cover-hero');
    expect(first.style.getPropertyValue('view-transition-name')).toBe('album-cover-hero');

    const cleanupSecond = setTemporaryViewTransitionName(second, 'album-cover-hero');
    expect(first.style.getPropertyValue('view-transition-name')).toBe('');
    expect(second.style.getPropertyValue('view-transition-name')).toBe('album-cover-hero');

    cleanupFirst();
    expect(second.style.getPropertyValue('view-transition-name')).toBe('album-cover-hero');

    cleanupSecond();
    expect(second.style.getPropertyValue('view-transition-name')).toBe('');
  });

  it('bypasses startViewTransition and still runs update + focus + onFinished under reduced motion', async () => {
    vi.stubGlobal('matchMedia', vi.fn().mockReturnValue({ matches: true }));
    const startViewTransitionSpy = vi.fn();
    Object.defineProperty(document, 'startViewTransition', {
      configurable: true,
      value: startViewTransitionSpy,
    });

    const target = document.createElement('button');
    target.textContent = 'Back to tile';
    document.body.append(target);

    const calls: string[] = [];
    await runViewTransition(
      () => {
        calls.push('update');
      },
      {
        focusElement: () => target,
        onFinished: () => {
          calls.push('finished');
        },
      },
    );

    expect(startViewTransitionSpy).not.toHaveBeenCalled();
    expect(calls).toEqual(['update', 'finished']);
    expect(document.activeElement).toBe(target);

    target.remove();
    vi.unstubAllGlobals();
  });
});
