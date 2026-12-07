import { prefersReducedMotion } from '#lib/motion/reduced-motion.svelte.ts';

type ViewTransitionLike = {
  finished: Promise<void>;
  ready: Promise<void>;
  updateCallbackDone: Promise<void>;
  skipTransition?: () => void;
};

type DocumentWithViewTransition = Document & {
  startViewTransition?: (callback: () => void | Promise<void>) => ViewTransitionLike;
};

export type RunViewTransitionOptions = {
  skip?: boolean;
  onFinished?: () => void;
  focusElement?: () => HTMLElement | null | undefined;
};

/*
Safely wraps `document.startViewTransition()` with progressive fallback for unsupported browsers
and automatic spatial-transition bypass under `prefers-reduced-motion: reduce`.
*/
export const runViewTransition = async (
  updateDOM: () => void | Promise<void>,
  options: RunViewTransitionOptions = {},
): Promise<void> => {
  const doc = (typeof document === 'undefined' ? undefined : document) as DocumentWithViewTransition | undefined;
  const startTransition = doc?.startViewTransition;

  if (!doc || typeof startTransition !== 'function' || options.skip || prefersReducedMotion()) {
    await updateDOM();
    options.focusElement?.()?.focus({ preventScroll: true });
    options.onFinished?.();
    return;
  }

  let transition: ViewTransitionLike;
  try {
    transition = startTransition.call(doc, updateDOM);
  } catch {
    await updateDOM();
    options.focusElement?.()?.focus({ preventScroll: true });
    options.onFinished?.();
    return;
  }

  try {
    await transition.finished;
  } catch {
    // Aborted or skipped view transitions resolve safely without propagating noise.
  } finally {
    options.focusElement?.()?.focus({ preventScroll: true });
    options.onFinished?.();
  }
};

const activeTransitionElements = new Map<string, HTMLElement>();

/*
Assigns a unique temporary `view-transition-name` to an element (clearing any stale
duplicate holder so the browser never aborts the transition) and returns a cleanup fn.
*/
export const setTemporaryViewTransitionName = (element: HTMLElement | null | undefined, name: string): (() => void) => {
  if (!element || !name) {
    return () => {};
  }

  const previous = activeTransitionElements.get(name);
  if (previous && previous !== element) {
    previous.style.removeProperty('view-transition-name');
  }

  activeTransitionElements.set(name, element);
  element.style.setProperty('view-transition-name', name);

  return () => {
    if (activeTransitionElements.get(name) === element) {
      activeTransitionElements.delete(name);
    }
    element.style.removeProperty('view-transition-name');
  };
};

let cachedSupportsDisplayTransition: boolean | undefined;

/*
Feature probe for discrete `display` transition support (Firefox 129+ parses
`transition-behavior: allow-discrete` without actually transitioning `display`).
*/
export const canTransitionDisplay = (): boolean => {
  if (cachedSupportsDisplayTransition !== undefined) {
    return cachedSupportsDisplayTransition;
  }

  if (
    typeof CSS === 'undefined' ||
    typeof CSS.supports !== 'function' ||
    !CSS.supports('transition-behavior', 'allow-discrete') ||
    typeof document === 'undefined' ||
    !document.body
  ) {
    return false;
  }

  const probe = document.createElement('div');
  // Shorthand here is intentional so browsers without allow-discrete reject it cleanly.
  probe.style.cssText = 'transition: display 1s allow-discrete !important; display: block;';
  document.body.append(probe);
  void getComputedStyle(probe).display;
  probe.style.display = 'none';
  cachedSupportsDisplayTransition = getComputedStyle(probe).display === 'block';
  probe.remove();
  return cachedSupportsDisplayTransition;
};

// Animates closing a top-layer or `[hidden]` element across browsers lacking `overlay` + discrete `display` transitions.
export const closeWithFallback = async (
  element: HTMLElement | null | undefined,
  onFinish: () => void,
): Promise<void> => {
  if (!element) {
    onFinish();
    return;
  }

  const supportsTopLayerExit =
    typeof CSS !== 'undefined' && Boolean(CSS.supports?.('overlay', 'auto')) && canTransitionDisplay();

  if (!supportsTopLayerExit && !prefersReducedMotion()) {
    element.dataset.closing = '';
    const animations = typeof element.getAnimations === 'function' ? element.getAnimations({ subtree: true }) : [];
    if (animations.length > 0) {
      await Promise.race([
        Promise.allSettled(animations.map((animation) => animation.finished)),
        new Promise((resolve) => setTimeout(resolve, 600)),
      ]);
    }
    if (!('closing' in element.dataset)) {
      return;
    }
    delete element.dataset.closing;
  }

  onFinish();
};
