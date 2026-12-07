<script lang="ts">
  import { isReducedMotion } from '#lib/motion/index.ts';
  import { Icon } from '@immich/ui';
  import { untrack } from 'svelte';

  type Props = {
    icon: string;
    active: boolean;
    size?: string;
    class?: string;
    'data-testid'?: string;
  };

  let { icon, active, size = '24', class: className = '', 'data-testid': testId }: Props = $props();

  let popping = $state(false);
  let wasActive = untrack(() => active);

  $effect(() => {
    if (active && !wasActive && !isReducedMotion()) {
      popping = false;
      requestAnimationFrame(() => {
        popping = true;
      });
    }
    wasActive = active;
  });
</script>

<span
  class={['inline-flex items-center justify-center', { 'motion-heart-pop': popping }, className]}
  onanimationend={() => (popping = false)}
>
  <Icon {icon} {size} data-testid={testId} />
</span>
