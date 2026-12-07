<script lang="ts">
  import Image from '#lib/components/Image.svelte';
  import { MOTION_TOKENS, isReducedMotion } from '#lib/motion/index.ts';
  import type { AdaptiveImageLoader, ImageQuality } from '#lib/utils/adaptive-image-loader.svelte.ts';
  import { untrack } from 'svelte';

  type Props = {
    adaptiveImageLoader: AdaptiveImageLoader;
    quality: ImageQuality;
    src: string | undefined;
    alt?: string;
    role?: string;
    ref?: HTMLImageElement;
    width: string;
    height: string;
    fetchpriority?: 'high' | 'low' | 'auto';
    onSettled?: (quality: ImageQuality) => void;
  };

  let {
    adaptiveImageLoader,
    quality,
    src,
    alt = '',
    role,
    ref = $bindable(),
    width,
    height,
    fetchpriority,
    onSettled,
  }: Props = $props();

  const shouldCrossfade = $derived(quality === 'preview' || quality === 'original');
  let revealed = $state(untrack(() => !(quality === 'preview' || quality === 'original')));
  let fadeTimer: ReturnType<typeof setTimeout> | undefined;

  $effect.pre(() => {
    void adaptiveImageLoader;
    void src;
    if (fadeTimer !== undefined) {
      clearTimeout(fadeTimer);
      fadeTimer = undefined;
    }
    revealed = !shouldCrossfade;
  });

  const handleImageLoaded = () => {
    adaptiveImageLoader.onLoad(quality);
    if (!shouldCrossfade) {
      onSettled?.(quality);
      return;
    }

    const decodePromise =
      ref && typeof ref.decode === 'function' ? ref.decode().catch(() => undefined) : Promise.resolve();

    void decodePromise.then(() => {
      if (isReducedMotion()) {
        revealed = true;
        onSettled?.(quality);
        return;
      }
      requestAnimationFrame(() => {
        revealed = true;
        fadeTimer = setTimeout(() => {
          fadeTimer = undefined;
          onSettled?.(quality);
        }, MOTION_TOKENS.durations.instant);
      });
    });
  };
</script>

{#key adaptiveImageLoader}
  <div
    class="absolute top-0"
    style:width
    style:height
    style:opacity={revealed ? 1 : 0}
    style:transition={shouldCrossfade && !isReducedMotion()
      ? `opacity ${MOTION_TOKENS.durations.instant}ms var(--motion-ease-opacity)`
      : undefined}
  >
    <Image
      {src}
      {fetchpriority}
      onStart={() => adaptiveImageLoader.onStart(quality)}
      onLoad={handleImageLoaded}
      onError={() => {
        adaptiveImageLoader.onError(quality);
        onSettled?.(quality);
      }}
      bind:ref
      class="pointer-events-auto size-full bg-transparent"
      {alt}
      {role}
      draggable={false}
      data-testid={quality}
    />
  </div>
{/key}
