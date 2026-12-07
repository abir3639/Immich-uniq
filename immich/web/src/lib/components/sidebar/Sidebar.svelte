<script lang="ts">
  import { clickOutside } from '#lib/actions/click-outside.ts';
  import { focusTrap } from '#lib/actions/focus-trap.ts';
  import { menuButtonId } from '#lib/components/shared-components/navigation-bar/NavigationBar.svelte';
  import { languageManager } from '#lib/managers/language-manager.svelte.ts';
  import { motionDuration } from '#lib/motion/index.ts';
  import { mediaQueryManager } from '#lib/stores/media-query-manager.svelte.ts';
  import { sidebarStore } from '#lib/stores/sidebar.svelte.ts';
  import { onMount, type Snippet } from 'svelte';

  interface Props {
    ariaLabel?: string;
    children?: Snippet;
  }

  let { ariaLabel, children }: Props = $props();

  const isHidden = $derived(!sidebarStore.isOpen && !mediaQueryManager.isFullSidebar);
  const isExpanded = $derived(sidebarStore.isOpen && !mediaQueryManager.isFullSidebar);

  let swipePointerId: number | null = $state(null);
  let swipeStartX = 0;

  onMount(() => {
    closeSidebar();
  });

  const closeSidebar = () => {
    if (!isExpanded) {
      return;
    }
    sidebarStore.reset();
    if (isHidden) {
      document.querySelector<HTMLButtonElement>(`#${menuButtonId}`)?.focus();
    }
  };

  const handlePointerDown = (event: PointerEvent) => {
    if (!isExpanded || !event.isPrimary) {
      return;
    }
    swipePointerId = event.pointerId;
    swipeStartX = event.clientX;
  };

  const handlePointerUp = (event: PointerEvent) => {
    if (swipePointerId !== event.pointerId) {
      return;
    }
    swipePointerId = null;
    const deltaX = event.clientX - swipeStartX;
    const swipedTowardEdge = languageManager.rtl ? deltaX > 64 : deltaX < -64;
    if (swipedTowardEdge) {
      closeSidebar();
    }
  };
</script>

<div class="relative z-30 w-0 sidebar:z-1 sidebar:h-full sidebar:w-64">
  <div
    aria-hidden="true"
    class={[
      'fixed inset-x-0 top-(--navbar-height-md) bottom-0 z-20 bg-black/30 transition-opacity sidebar:hidden',
      isExpanded ? 'pointer-events-auto opacity-100' : 'pointer-events-none opacity-0',
    ]}
    style:transition-duration="{motionDuration(220, 0)}ms"
  ></div>

  <nav
    id="sidebar"
    aria-label={ariaLabel}
    tabindex="-1"
    class={[
      'fixed inset-s-0 top-(--navbar-height-md) bottom-0 z-30 w-[min(100vw,16rem)] immich-scrollbar overflow-x-hidden overflow-y-auto bg-light pt-8 transition-transform sidebar:static sidebar:z-1 sidebar:h-auto sidebar:w-64 sidebar:translate-x-0 sidebar:rtl:translate-x-0',
      sidebarStore.isOpen || mediaQueryManager.isFullSidebar
        ? 'translate-x-0'
        : '-translate-x-full rtl:translate-x-full',
      isExpanded && 'border-r shadow-2xl dark:border-e-immich-dark-gray',
    ]}
    style:transition-duration="{motionDuration(240, 0)}ms"
    style:transition-timing-function="var(--motion-ease-decelerate)"
    data-testid="sidebar-parent"
    inert={isHidden}
    onpointerdown={handlePointerDown}
    onpointerup={handlePointerUp}
    onpointercancel={() => (swipePointerId = null)}
    {@attach clickOutside({ onOutclick: closeSidebar, onEscape: isExpanded ? closeSidebar : undefined })}
    {@attach focusTrap({ active: isExpanded })}
  >
    <div class="flex h-max min-h-full flex-col gap-1 pe-6">
      {@render children?.()}
    </div>
  </nav>
</div>
