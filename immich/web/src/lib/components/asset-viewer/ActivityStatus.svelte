<script lang="ts">
  import { assetViewerManager } from '#lib/managers/asset-viewer-manager.svelte.ts';
  import { locale } from '#lib/stores/preferences.store.ts';
  import type { ActivityResponseDto } from '@immich/sdk';
  import { Button } from '@immich/ui';
  import { mdiCommentOutline, mdiThumbUp, mdiThumbUpOutline } from '@mdi/js';
  import { t } from 'svelte-i18n';

  interface Props {
    isLiked: ActivityResponseDto | null;
    numberOfComments: number | undefined;
    numberOfLikes: number | undefined;
    disabled: boolean;
    onFavorite: () => void;
  }

  let { isLiked, numberOfComments, numberOfLikes, disabled, onFavorite }: Props = $props();

  let previousLiked = $state(Boolean(isLiked));
  let popLike = $state(false);
  let popTimer: ReturnType<typeof setTimeout> | undefined;

  $effect(() => {
    const likedNow = Boolean(isLiked);
    if (likedNow && !previousLiked) {
      popLike = true;
      clearTimeout(popTimer);
      popTimer = setTimeout(() => {
        popLike = false;
      }, 360);
    }
    previousLiked = likedNow;
  });
</script>

<div class="flex items-center justify-center gap-1 rounded-full border bg-subtle/70 p-1">
  <Button
    {disabled}
    onclick={onFavorite}
    aria-label={$t('like')}
    aria-pressed={!!isLiked}
    leadingIcon={isLiked ? mdiThumbUp : mdiThumbUpOutline}
    shape="round"
    size="large"
    variant="ghost"
    color={isLiked ? 'primary' : 'secondary'}
    class="motion-press p-3 text-base {popLike ? 'motion-heart-pop' : ''}"
  >
    {#if numberOfLikes}
      {numberOfLikes.toLocaleString($locale)}
    {/if}
  </Button>
  <Button
    onclick={() => assetViewerManager.toggleActivityPanel()}
    aria-label={$t('activity')}
    leadingIcon={mdiCommentOutline}
    shape="round"
    size="large"
    variant="ghost"
    color="secondary"
    class="p-3 text-base"
  >
    {#if numberOfComments}
      {numberOfComments.toLocaleString($locale)}
    {/if}
  </Button>
</div>
