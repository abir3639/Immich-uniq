<script lang="ts">
  import { isReducedMotion } from '#lib/motion/index.ts';
  import { ThemePreference, ThemeSwitcher, themeManager } from '@immich/ui';
  import { onDestroy } from 'svelte';

  let resetTimer: ReturnType<typeof setTimeout> | undefined;

  const handlePointerCapture = () => {
    if (isReducedMotion()) {
      return;
    }
    const root = document.documentElement;
    root.classList.add('theme-transitioning');
    clearTimeout(resetTimer);
    resetTimer = setTimeout(() => {
      root.classList.remove('theme-transitioning');
    }, 260);
  };

  onDestroy(() => {
    clearTimeout(resetTimer);
    if (typeof document !== 'undefined') {
      document.documentElement.classList.remove('theme-transitioning');
    }
  });
</script>

{#if themeManager.preference !== ThemePreference.System}
  <span class="motion-press inline-flex" role="presentation" onpointerdown={handlePointerCapture}>
    <ThemeSwitcher size="medium" color="secondary" />
  </span>
{/if}
