<script lang="ts">
  import { focusTrap } from '#lib/actions/focus-trap.ts';
  import OnEvents from '#lib/components/OnEvents.svelte';
  import AssetViewerNavBar from '#lib/components/asset-viewer/AssetViewerNavBar.svelte';
  import { preloadManager } from '#lib/components/asset-viewer/PreloadManager.svelte.ts';
  import NextAssetAction from '#lib/components/asset-viewer/actions/NextAssetAction.svelte';
  import PreviousAssetAction from '#lib/components/asset-viewer/actions/PreviousAssetAction.svelte';
  import { ProjectionType } from '#lib/constants.ts';
  import { assetViewerManager, type TransitionOriginRect } from '#lib/managers/asset-viewer-manager.svelte.ts';
  import { authManager } from '#lib/managers/auth-manager.svelte.ts';
  import { EditToolType, editManager } from '#lib/managers/edit/edit-manager.svelte.ts';
  import type { TimelineAsset } from '#lib/managers/timeline-manager/types.ts';
  import {
    MOTION_TOKENS,
    attachViewerGestures,
    createSpringAnimator,
    isReducedMotion,
    prefersReducedMotion,
    type SpringAnimator,
  } from '#lib/motion/index.ts';
  import {
    createActivityMutation,
    deleteActivityMutation,
    getActivityStatisticsQuery,
    getMyLikeQuery,
  } from '#lib/queries/activity.query.ts';
  import { getAssetInfoQuery, getAssetOcrQuery } from '#lib/queries/asset.query.ts';
  import { createQuery, executeMutation, queryClient } from '#lib/queries/client.ts';
  import { getFacesQuery } from '#lib/queries/face.query.ts';
  import { QueryKeys } from '#lib/queries/query-keys.ts';
  import { getStackQuery } from '#lib/queries/stack.query.ts';
  import { getAssetActions } from '#lib/services/asset.service.ts';
  import { ocrManager } from '#lib/stores/ocr.svelte.ts';
  import { alwaysLoadOriginalVideo } from '#lib/stores/preferences.store.ts';
  import { SlideshowNavigation, SlideshowState, slideshowStore } from '#lib/stores/slideshow.store.ts';
  import { getAssetUrls, getSharedLink, handlePromiseError } from '#lib/utils.ts';
  import { navigateToAsset } from '#lib/utils/asset-utils.ts';
  import { scaleToFit } from '#lib/utils/container-utils.ts';
  import { handleError } from '#lib/utils/handle-error.ts';
  import { InvocationTracker } from '#lib/utils/invocationTracker.ts';
  import { navigate } from '#lib/utils/navigation.ts';
  import { SlideshowHistory } from '#lib/utils/slideshow-history.ts';
  import { toTimelineAsset } from '#lib/utils/timeline-util.ts';
  import {
    AssetTypeEnum,
    ReactionType,
    type AlbumResponseDto,
    type AssetResponseDto,
    type PersonResponseDto,
    type StackResponseDto,
  } from '@immich/sdk';
  import { CommandPaletteDefaultProvider, shortcuts } from '@immich/ui';
  import { type MutationMeta } from '@tanstack/svelte-query';
  import { onDestroy, onMount, untrack } from 'svelte';
  import { t } from 'svelte-i18n';
  import { fly } from 'svelte/transition';
  import { browser } from '$app/env';
  import Thumbnail from '../assets/thumbnail/Thumbnail.svelte';
  import ActivityStatus from './ActivityStatus.svelte';
  import ActivityViewer from './ActivityViewer.svelte';
  import DetailPanel from './DetailPanel.svelte';
  import ImagePanoramaViewer from './ImagePanoramaViewer.svelte';
  import OcrButton from './OcrButton.svelte';
  import PhotoViewer from './PhotoViewer.svelte';
  import SlideshowBar from './SlideshowBar.svelte';
  import SlideshowMetadataOverlay from './SlideshowMetadataOverlay.svelte';
  import VideoWrapperViewer from './VideoWrapperViewer.svelte';
  import EditorPanel from './editor/EditorPanel.svelte';
  import CropArea from './editor/transform-tool/CropArea.svelte';

  export type AssetCursor = {
    current: AssetResponseDto;
    nextAsset?: AssetResponseDto;
    previousAsset?: AssetResponseDto;
  };

  interface Props {
    cursor: AssetCursor;
    showNavigation?: boolean;
    withStacked?: boolean;
    isShared?: boolean;
    album?: AlbumResponseDto;
    person?: PersonResponseDto;
    onAssetChange?: (asset: AssetResponseDto) => void;
    onClose?: (assetId: string) => void;
    onRandom?: () => Promise<{ id: string } | undefined>;
  }

  let {
    cursor,
    showNavigation = true,
    withStacked = false,
    isShared = false,
    album,
    person,
    onAssetChange,
    onClose,
    onRandom,
  }: Props = $props();

  const {
    restartProgress: restartSlideshowProgress,
    stopProgress: stopSlideshowProgress,
    slideshowNavigation,
    slideshowState,
    slideshowRepeat,
    slideshowAutoplay,
  } = slideshowStore;
  const stackThumbnailSize = 60;
  const stackSelectedThumbnailSize = 65;

  let previewStackedAsset: AssetResponseDto | undefined = $state();

  const asset = $derived(previewStackedAsset ?? cursor.current);
  let deletedStackId = $state<string>();
  const currentStackId = $derived(withStacked && !authManager.isSharedLink ? cursor.current.stack?.id : undefined);
  const stackId = $derived(currentStackId === deletedStackId ? undefined : currentStackId);
  const activityParams = $derived({ albumId: album?.id ?? '', assetId: asset.id });
  const isActivityEnabled = $derived(!!album && isShared && authManager.authenticated);
  let sharedLink = getSharedLink();
  const queries = {
    stack: createQuery(() => ({ ...getStackQuery(stackId ?? ''), enabled: !!stackId })),
    activityStatistics: createQuery(() => ({
      ...getActivityStatisticsQuery(activityParams),
      enabled: isActivityEnabled,
    })),
    myLike: createQuery(() => ({ ...getMyLikeQuery(activityParams), enabled: isActivityEnabled })),
    ocr: createQuery(() => ({ ...getAssetOcrQuery(asset.id), enabled: !sharedLink })),
    faces: createQuery(() => ({ ...getFacesQuery(asset.id), enabled: !sharedLink })),
  };
  const stack = $derived(
    queries.stack.data?.assets.some(({ id }) => id === cursor.current.id) ? queries.stack.data : undefined,
  );
  const commentCount = $derived(queries.activityStatistics.data?.comments ?? 0);
  const likeCount = $derived(queries.activityStatistics.data?.likes ?? 0);
  const myLike = $derived(queries.myLike.data ?? null);
  const ocrData = $derived(queries.ocr.data ?? []);
  const assetFaces = $derived(queries.faces.data ?? []);
  const nextAsset = $derived(cursor.nextAsset);
  const previousAsset = $derived(cursor.previousAsset);
  let fullscreenElement = $state<Element>();

  let isPlayingOriginalVideo = $state($alwaysLoadOriginalVideo);
  let slideshowStartAssetId = $state<string>();

  const setPlayOriginalVideo = (value: boolean) => {
    isPlayingOriginalVideo = value;
  };

  const handleFavorite = async () => {
    if (!album || !album.isActivityEnabled) {
      return;
    }

    const meta: MutationMeta = { error: { toast: 'errors.unable_to_change_favorite' } };
    await (myLike
      ? executeMutation(() => deleteActivityMutation(meta), [{ id: myLike.id }])
      : executeMutation(
          () => createActivityMutation(meta),
          [{ activityCreateDto: { ...activityParams, type: ReactionType.Like } }],
        ));
  };

  const onAssetUpdate = (updatedAsset: AssetResponseDto) => {
    if (asset.id !== updatedAsset.id) {
      return;
    }

    cursor = { ...cursor, current: updatedAsset };
    if (assetViewerManager.asset?.id === updatedAsset.id) {
      assetViewerManager.setAsset(updatedAsset);
    }
  };

  const onAssetsRestore = (assetIds: string[]) => {
    if (assetIds.includes(asset.id)) {
      onAssetUpdate({ ...asset, isTrashed: false });
    }
  };

  const onAssetsUndoArchive = async (assets: TimelineAsset[]) => {
    if (assets.length === 0) {
      return;
    }
    const restoredAsset = assets[0];
    await assetViewerManager.setAssetId(restoredAsset.id);
    await navigate({ targetRoute: 'current', assetId: restoredAsset.id });
  };

  const onStackDelete = ({ id }: { id: string }) => {
    deletedStackId = id;
    closeViewer();
  };

  const onStackUpdate = ({ id, assets }: StackResponseDto) => {
    if (stackId === id && assets.every((stackedAsset) => stackedAsset.id !== cursor.current.id)) {
      showStackedAsset(assets[0]);
    }
  };

  const showStackedAsset = (stackedAsset: AssetResponseDto) => {
    cursor = { ...cursor, current: { ...stackedAsset, stack: cursor.current.stack } };
  };

  const onPersonThumbnailReady = ({ id: personId }: { id: string }) => {
    if (person && person.id !== personId) {
      return;
    }

    return queryClient.invalidateQueries({ queryKey: QueryKeys.faces({ id: asset.id }) });
  };

  let stageContainer = $state<HTMLDivElement>();
  let stageWidth = $state(0);
  let stageHeight = $state(0);

  let flightPhase = $state<'idle' | 'opening' | 'closing'>('idle');
  let flightProgress = $state(1);
  let flightOrigin = $state<TransitionOriginRect | null>(null);
  let closingRequested = $state(false);
  let fallbackFadeOut = $state(false);

  let dismissDx = $state(0);
  let dismissDy = $state(0);
  let dismissScale = $state(1);
  let dismissRadius = $state(0);
  let dismissBackdrop = $state(1);
  let isDismissDragging = $state(false);

  let carouselX = $state(0);
  let isCarouselDragging = $state(false);
  let directionalOffsetX = $state(0);

  let flightSpring: SpringAnimator | null = null;
  let dismissSpring: SpringAnimator | null = null;
  let carouselSpring: SpringAnimator | null = null;
  let directionalSpring: SpringAnimator | null = null;
  let fallbackCloseTimer: ReturnType<typeof setTimeout> | undefined;

  const stopMotionControllers = () => {
    flightSpring?.stop();
    dismissSpring?.stop();
    carouselSpring?.stop();
    directionalSpring?.stop();
    if (fallbackCloseTimer !== undefined) {
      clearTimeout(fallbackCloseTimer);
      fallbackCloseTimer = undefined;
    }
  };

  onMount(() => {
    syncAssetViewerOpenClass(true);
    const origin = untrack(() => assetViewerManager.transitionOrigin);
    if (origin && origin.assetId === asset.id && !prefersReducedMotion()) {
      flightOrigin = origin;
      flightPhase = 'opening';
      flightProgress = 0;
      assetViewerManager.hiddenGridAssetId = origin.assetId;

      flightSpring = createSpringAnimator({
        initialValue: 0,
        config: MOTION_TOKENS.springs.sharedElement,
        onUpdate: (value) => {
          flightProgress = value;
        },
        onComplete: () => {
          if (flightPhase === 'opening') {
            flightPhase = 'idle';
            flightOrigin = null;
            assetViewerManager.hiddenGridAssetId = null;
            assetViewerManager.transitionOrigin = null;
          }
        },
      });
      flightSpring.setTarget(1);
    }

    const slideshowStateUnsubscribe = slideshowState.subscribe((value) => {
      if (value === SlideshowState.PlaySlideshow) {
        slideshowHistory.reset();
        slideshowHistory.queue(toTimelineAsset(asset));
        handlePromiseError(handlePlaySlideshow());
      } else if (value === SlideshowState.StopSlideshow) {
        handlePromiseError(handleStopSlideshow());
      }
    });

    const slideshowNavigationUnsubscribe = slideshowNavigation.subscribe((value) => {
      if (value !== SlideshowNavigation.Shuffle) {
        return;
      }

      slideshowHistory.reset();
      slideshowHistory.queue(toTimelineAsset(asset));
    });

    return () => {
      slideshowStateUnsubscribe();
      slideshowNavigationUnsubscribe();
    };
  });

  onDestroy(() => {
    stopMotionControllers();
    assetViewerManager.clearTransitionState();
    assetViewerManager.resetPanelState();
    syncAssetViewerOpenClass(false);
    preloadManager.destroy();
  });

  const finishClose = (closeAssetId: string) => {
    assetViewerManager.clearTransitionState();
    onClose?.(closeAssetId);
  };

  const requestClose = async (targetAssetId?: string, releaseVelocityY = 0) => {
    const closeAssetId = targetAssetId ?? stack?.primaryAssetId ?? asset.id;
    if (!onClose) {
      return;
    }
    if (closingRequested) {
      return;
    }

    // Mid-flight interruption & reversal if closing the same asset while still opening.
    if (
      flightPhase === 'opening' &&
      flightOrigin &&
      flightOrigin.assetId === closeAssetId &&
      flightSpring &&
      !prefersReducedMotion()
    ) {
      closingRequested = true;
      flightPhase = 'closing';
      const reverseSpring = createSpringAnimator({
        initialValue: flightProgress,
        config: MOTION_TOKENS.springs.sharedElement,
        onUpdate: (value) => {
          flightProgress = value;
        },
        onComplete: () => finishClose(closeAssetId),
      });
      flightSpring.stop();
      flightSpring = reverseSpring;
      reverseSpring.setTarget(0, -Math.max(0.8, Math.abs(flightSpring.velocity)));
      return;
    }

    closingRequested = true;
    stopMotionControllers();

    if (prefersReducedMotion()) {
      fallbackFadeOut = true;
      fallbackCloseTimer = setTimeout(() => finishClose(closeAssetId), MOTION_TOKENS.durations.reducedFade);
      return;
    }

    const targetRect = await assetViewerManager.prepareReturnTargetRect(closeAssetId);
    if (targetRect) {
      flightOrigin = targetRect;
      flightPhase = 'closing';
      assetViewerManager.hiddenGridAssetId = closeAssetId;

      const startDx = dismissDx + carouselX;
      const startDy = dismissDy;
      const startScale = dismissScale;
      const startRadius = dismissRadius;
      const startBackdrop = dismissBackdrop;

      const closeSpring = createSpringAnimator({
        initialValue: 1,
        config: MOTION_TOKENS.springs.sharedElement,
        onUpdate: (p) => {
          flightProgress = p;
          dismissDx = startDx * p;
          dismissDy = startDy * p;
          dismissScale = 1 + (startScale - 1) * p;
          dismissRadius = startRadius * p;
          dismissBackdrop = startBackdrop * p;
        },
        onComplete: () => finishClose(closeAssetId),
      });
      flightSpring = closeSpring;
      const normVelocity = Math.min(4, Math.max(0.4, Math.abs(releaseVelocityY) / 500));
      closeSpring.setTarget(0, -normVelocity);
      return;
    }

    fallbackFadeOut = true;
    const fadeSpring = createSpringAnimator({
      initialValue: 1,
      config: MOTION_TOKENS.springs.sharedElement,
      onUpdate: (p) => {
        flightProgress = p;
        dismissScale = 0.88 + 0.12 * p;
        dismissBackdrop = p;
      },
      onComplete: () => finishClose(closeAssetId),
    });
    flightSpring = fadeSpring;
    fadeSpring.setTarget(0);
  };

  const closeViewer = () => {
    void requestClose(asset.id);
  };

  const closeEditor = async () => {
    if (editManager.hasAppliedEdits) {
      const refreshedAsset = await queryClient.query(getAssetInfoQuery({ id: asset.id }));
      onAssetChange?.(refreshedAsset);
      assetViewerManager.setAsset(refreshedAsset);
    }
    assetViewerManager.closeEditor();
  };

  const tracker = new InvocationTracker();
  const navigateAsset = (order?: 'previous' | 'next') => {
    if (!order) {
      if ($slideshowState === SlideshowState.PlaySlideshow) {
        order = $slideshowNavigation === SlideshowNavigation.AscendingOrder ? 'previous' : 'next';
      } else {
        return;
      }
    }

    preloadManager.cancelBeforeNavigation(order);

    if (tracker.isActive()) {
      return;
    }

    void tracker.invoke(async () => {
      const isShuffle =
        $slideshowState === SlideshowState.PlaySlideshow && $slideshowNavigation === SlideshowNavigation.Shuffle;

      let hasNext: boolean;

      if (isShuffle) {
        hasNext = order === 'previous' ? slideshowHistory.previous() : slideshowHistory.next();
        if (!hasNext) {
          const randomItem = await onRandom?.();
          if (randomItem) {
            slideshowHistory.queue(randomItem);
            hasNext = true;
          }
        }
      } else {
        hasNext =
          order === 'previous' ? await navigateToAsset(cursor.previousAsset) : await navigateToAsset(cursor.nextAsset);
        if (hasNext && !prefersReducedMotion() && carouselX === 0) {
          directionalSpring?.stop();
          const startShift = order === 'next' ? 32 : -32;
          directionalOffsetX = startShift;
          directionalSpring = createSpringAnimator({
            initialValue: startShift,
            config: MOTION_TOKENS.springs.snappy,
            onUpdate: (value) => {
              directionalOffsetX = value;
            },
          });
          directionalSpring.setTarget(0);
        }
      }

      if ($slideshowState !== SlideshowState.PlaySlideshow) {
        return;
      }

      if (hasNext) {
        $restartSlideshowProgress = true;
        return;
      }

      if ($slideshowRepeat && slideshowStartAssetId) {
        await assetViewerManager.setAssetId(slideshowStartAssetId);
        $restartSlideshowProgress = true;
        return;
      }

      await handleStopSlideshow();
    }, $t('error_while_navigating'));
  };

  const navigateStack = (direction: 'previous' | 'next') => {
    if (!stack || !withStacked || assetViewerManager.isShowEditor) {
      return;
    }
    const currentIndex = stack.assets.findIndex(({ id }) => id === asset.id);
    if (currentIndex === -1) {
      return;
    }
    const nextIndex = direction === 'previous' ? currentIndex - 1 : currentIndex + 1;
    if (nextIndex < 0 || nextIndex >= stack.assets.length) {
      return;
    }
    showStackedAsset(stack.assets[nextIndex]);
  };

  /** Slide show mode */

  let assetViewerHtmlElement = $state<HTMLElement>();

  const slideshowHistory = new SlideshowHistory((asset) => {
    handlePromiseError(assetViewerManager.setAssetId(asset.id).then(() => ($restartSlideshowProgress = true)));
  });

  const handleVideoStarted = () => {
    if ($slideshowState === SlideshowState.PlaySlideshow) {
      $stopSlideshowProgress = true;
    }
  };

  const handlePlaySlideshow = async () => {
    slideshowStartAssetId = asset.id;
    if (!$slideshowAutoplay) {
      $slideshowState = SlideshowState.PauseSlideshow;
    }
    try {
      await assetViewerHtmlElement?.requestFullscreen?.();
    } catch (error) {
      handleError(error, $t('errors.unable_to_enter_fullscreen'));
      $slideshowState = SlideshowState.StopSlideshow;
    }
  };

  const handleStopSlideshow = async () => {
    try {
      if (document.fullscreenElement) {
        await document.exitFullscreen();
      }
    } catch (error) {
      handleError(error, $t('errors.unable_to_exit_fullscreen'));
    } finally {
      $stopSlideshowProgress = true;
      $slideshowState = SlideshowState.None;
    }
  };

  const handleStackedAssetMouseEvent = (isMouseOver: boolean, stackedAsset: AssetResponseDto) => {
    previewStackedAsset = isMouseOver ? stackedAsset : undefined;
  };

  let isFullScreen = $derived(!!fullscreenElement);

  $effect(() => {
    if (album && !album.isActivityEnabled && commentCount === 0) {
      assetViewerManager.closeActivityPanel();
    }
  });

  const syncAssetViewerOpenClass = (isOpen: boolean) => {
    if (browser) {
      document.body.classList.toggle('asset-viewer-open', isOpen);
    }
  };

  $effect(() => {
    void asset;
    ocrManager.clear();
  });

  let lastCursor = $state<AssetCursor>();

  $effect(() => {
    if (cursor.current.id === lastCursor?.current.id) {
      return;
    }
    if (lastCursor) {
      preloadManager.updateAfterNavigation(lastCursor, cursor, sharedLink);
    }
    if (!lastCursor) {
      preloadManager.initializePreloads(cursor, sharedLink);
    }
    lastCursor = cursor;
  });

  const viewerKind = $derived.by(() => {
    if (previewStackedAsset) {
      return previewStackedAsset.type === AssetTypeEnum.Image ? 'PhotoViewer' : 'StackVideoViewer';
    }
    if (asset.type === AssetTypeEnum.Video) {
      return 'VideoViewer';
    }
    if (assetViewerManager.isPlayingMotionPhoto && asset.livePhotoVideoId) {
      return 'LiveVideoViewer';
    }

    if (
      asset.exifInfo?.projectionType === ProjectionType.EQUIRECTANGULAR ||
      (asset.originalPath && asset.originalPath.toLowerCase().endsWith('.insp'))
    ) {
      return 'ImagePanaramaViewer';
    }
    if (assetViewerManager.isShowEditor && editManager.selectedTool?.type === EditToolType.Transform) {
      return 'CropArea';
    }
    return 'PhotoViewer';
  });

  const showActivityStatus = $derived(
    $slideshowState === SlideshowState.None &&
      isShared &&
      ((album && album.isActivityEnabled) || commentCount > 0) &&
      !queries.activityStatistics.isLoading,
  );
  const showOcrButton = $derived(
    $slideshowState === SlideshowState.None &&
      asset.type === AssetTypeEnum.Image &&
      !assetViewerManager.isShowEditor &&
      ocrData.length > 0,
  );
  const { Tag, TagPeople } = $derived(getAssetActions($t, asset));
  const showDetailPanel = $derived(
    asset.hasMetadata &&
      $slideshowState === SlideshowState.None &&
      assetViewerManager.isShowDetailPanel &&
      !assetViewerManager.isShowEditor,
  );

  const stageW = $derived(stageWidth > 0 ? stageWidth : typeof window === 'undefined' ? 1280 : window.innerWidth);
  const stageH = $derived(stageHeight > 0 ? stageHeight : typeof window === 'undefined' ? 720 : window.innerHeight);

  const fittedStageSize = $derived.by(() => {
    const rawW = asset.width && asset.width > 0 ? asset.width : (flightOrigin?.width ?? stageW);
    const rawH = asset.height && asset.height > 0 ? asset.height : (flightOrigin?.height ?? stageH);
    const fitted = scaleToFit({ width: rawW, height: rawH }, { width: stageW, height: stageH });
    return {
      width: Math.max(1, fitted.width),
      height: Math.max(1, fitted.height),
    };
  });

  const stageMotion = $derived.by(() => {
    const activeTransform =
      flightPhase !== 'idle' ||
      isDismissDragging ||
      isCarouselDragging ||
      fallbackFadeOut ||
      dismissDx !== 0 ||
      dismissDy !== 0 ||
      dismissScale !== 1 ||
      carouselX !== 0 ||
      directionalOffsetX !== 0;

    if (!activeTransform) {
      return {
        transform: undefined as string | undefined,
        clipPath: undefined as string | undefined,
        willChange: undefined as string | undefined,
      };
    }

    if (flightPhase !== 'idle' && flightOrigin) {
      const p = flightProgress;
      const inv = 1 - p;
      const tW = fittedStageSize.width;
      const tH = fittedStageSize.height;
      const tCx = stageW / 2;
      const tCy = stageH / 2;
      const oCx = flightOrigin.left + flightOrigin.width / 2;
      const oCy = flightOrigin.top + flightOrigin.height / 2;
      const s0 = Math.max(flightOrigin.width / tW, flightOrigin.height / tH, 0.05);
      const cropX = Math.max(0, (tW - flightOrigin.width / s0) / 2);
      const cropY = Math.max(0, (tH - flightOrigin.height / s0) / 2);
      const r0 = flightOrigin.borderRadius / s0;

      const tx = (oCx - tCx) * inv + (dismissDx + carouselX + directionalOffsetX) * p;
      const ty = (oCy - tCy) * inv + dismissDy * p;
      const scaleVal = s0 * inv + dismissScale * p;
      const clipY = cropY * inv;
      const clipX = cropX * inv;
      const clipR = r0 * inv + dismissRadius * p;

      return {
        transform: `translate3d(${tx}px, ${ty}px, 0) scale(${scaleVal})`,
        clipPath:
          clipY > 0.5 || clipX > 0.5 || clipR > 0.5 ? `inset(${clipY}px ${clipX}px round ${clipR}px)` : undefined,
        willChange: 'transform',
      };
    }

    const tx = dismissDx + carouselX + directionalOffsetX;
    const ty = dismissDy;
    return {
      transform: `translate3d(${tx}px, ${ty}px, 0) scale(${dismissScale})`,
      clipPath: dismissRadius > 0.5 ? `inset(0px round ${dismissRadius}px)` : undefined,
      willChange: 'transform',
    };
  });

  const backdropOpacity = $derived.by(() => {
    if (fallbackFadeOut) {
      return 0;
    }
    if (flightPhase !== 'idle') {
      return Math.min(1, Math.max(0, flightProgress * dismissBackdrop));
    }
    return Math.min(1, Math.max(0, dismissBackdrop));
  });

  const chromeOpacity = $derived.by(() => {
    if (closingRequested || isDismissDragging || fallbackFadeOut) {
      return 0;
    }
    if (flightPhase === 'opening') {
      return Math.min(1, Math.max(0, (flightProgress - 0.35) / 0.65));
    }
    return 1;
  });

  const gestureAttachment = (node: HTMLElement) =>
    attachViewerGestures(node, {
      canStartGesture: () =>
        !closingRequested &&
        assetViewerManager.zoom <= 1.02 &&
        !assetViewerManager.isShowEditor &&
        !ocrManager.showOverlay &&
        !assetViewerManager.isFaceEditMode &&
        $slideshowState === SlideshowState.None,
      canGoPrevious: () => Boolean(previousAsset),
      canGoNext: () => Boolean(nextAsset),
      getViewportSize: () => ({ width: stageW, height: stageH }),
      getCurrentOffsets: () => ({ dx: dismissDx + carouselX, dy: dismissDy }),
      onGestureStart: (axis) => {
        dismissSpring?.stop();
        carouselSpring?.stop();
        if (axis === 'vertical-dismiss') {
          isDismissDragging = true;
        } else {
          isCarouselDragging = true;
        }
      },
      onDismissMove: (payload) => {
        dismissDx = payload.dx;
        dismissDy = payload.dy;
        dismissScale = payload.scale;
        dismissRadius = payload.borderRadius;
        dismissBackdrop = payload.backdropOpacity;
      },
      onDismissCommit: (payload) => {
        isDismissDragging = false;
        void requestClose(stack?.primaryAssetId ?? asset.id, payload.vy);
      },
      onDismissCancel: (payload) => {
        isDismissDragging = false;
        const startDx = payload.dx;
        const startDy = payload.dy;
        const startScale = payload.scale;
        const startRadius = payload.borderRadius;
        const startBackdrop = payload.backdropOpacity;
        dismissSpring?.stop();
        dismissSpring = createSpringAnimator({
          initialValue: 1,
          config: MOTION_TOKENS.springs.gesture,
          onUpdate: (t) => {
            dismissDx = startDx * t;
            dismissDy = startDy * t;
            dismissScale = 1 + (startScale - 1) * t;
            dismissRadius = startRadius * t;
            dismissBackdrop = 1 + (startBackdrop - 1) * t;
          },
        });
        dismissSpring.setTarget(0, -Math.min(3, Math.abs(payload.vy) / 600));
      },
      onHorizontalMove: (payload) => {
        carouselX = payload.dx;
      },
      onHorizontalCommit: (direction, payload) => {
        isCarouselDragging = false;
        const targetOffset = direction === 'next' ? -(stageW + 24) : stageW + 24;
        if (prefersReducedMotion()) {
          carouselX = 0;
          navigateAsset(direction);
          return;
        }
        carouselSpring?.stop();
        carouselSpring = createSpringAnimator({
          initialValue: payload.dx,
          config: MOTION_TOKENS.springs.gesture,
          onUpdate: (val) => {
            carouselX = val;
          },
          onComplete: () => {
            carouselX = 0;
            navigateAsset(direction);
          },
        });
        carouselSpring.setTarget(targetOffset, payload.vx);
      },
      onHorizontalCancel: (payload) => {
        isCarouselDragging = false;
        carouselSpring?.stop();
        carouselSpring = createSpringAnimator({
          initialValue: payload.dx,
          config: MOTION_TOKENS.springs.gesture,
          onUpdate: (val) => {
            carouselX = val;
          },
        });
        carouselSpring.setTarget(0, payload.vx);
      },
    });
</script>

<CommandPaletteDefaultProvider name={$t('assets')} actions={[Tag, TagPeople]} />
<OnEvents
  {onAssetUpdate}
  {onAssetsRestore}
  {onAssetsUndoArchive}
  {onStackDelete}
  {onStackUpdate}
  {onPersonThumbnailReady}
/>

<svelte:document
  bind:fullscreenElement
  {@attach shortcuts([
    { shortcut: { key: 'ArrowUp' }, onShortcut: () => navigateStack('previous') },
    { shortcut: { key: 'ArrowDown' }, onShortcut: () => navigateStack('next') },
  ])}
></svelte:document>

<section
  id="immich-asset-viewer"
  class="fixed inset-s-0 top-0 grid size-full grid-cols-4 grid-rows-[64px_1fr] overflow-hidden bg-transparent"
  {@attach focusTrap()}
  bind:this={assetViewerHtmlElement}
>
  <div
    class="pointer-events-none fixed inset-0 -z-2"
    style:background-color={`rgba(0, 0, 0, ${backdropOpacity})`}
    style:transition={fallbackFadeOut && isReducedMotion()
      ? `background-color ${MOTION_TOKENS.durations.reducedFade}ms linear`
      : undefined}
  ></div>

  <!-- Top navigation bar -->
  {#if $slideshowState === SlideshowState.None && !assetViewerManager.isShowEditor}
    <div
      class="pointer-events-none col-span-4 col-start-1 row-span-1 row-start-1 transition-opacity duration-150"
      style:opacity={chromeOpacity}
    >
      <AssetViewerNavBar
        {asset}
        {album}
        {person}
        {stack}
        onClose={onClose ? () => void requestClose(stack?.primaryAssetId ?? asset.id) : undefined}
        {isPlayingOriginalVideo}
        {setPlayOriginalVideo}
      />
    </div>
  {/if}

  {#if $slideshowState !== SlideshowState.None}
    <div class="absolute inset-s-0 top-0 flex w-full justify-start">
      <SlideshowBar
        {isFullScreen}
        assetType={previewStackedAsset?.type ?? asset.type}
        onSetToFullScreen={() => assetViewerHtmlElement?.requestFullscreen?.()}
        onPrevious={() => navigateAsset('previous')}
        onNext={() => navigateAsset('next')}
        onClose={() => ($slideshowState = SlideshowState.StopSlideshow)}
      />
    </div>
  {/if}

  {#if $slideshowState === SlideshowState.None && showNavigation && !assetViewerManager.isShowEditor && !assetViewerManager.isFaceEditMode && previousAsset}
    <div
      class="col-span-1 col-start-1 row-span-full row-start-1 my-auto justify-self-start transition-opacity duration-150"
      style:opacity={chromeOpacity}
    >
      <PreviousAssetAction onPreviousAsset={() => navigateAsset('previous')} />
    </div>
  {/if}

  <!-- Asset Viewer -->
  <div
    data-testid="viewer-content"
    class="relative z-[-1] col-span-4 col-start-1 row-span-full row-start-1"
    bind:this={stageContainer}
    bind:clientWidth={stageWidth}
    bind:clientHeight={stageHeight}
    {@attach gestureAttachment}
  >
    {#if Math.abs(carouselX) > 0.5 && previousAsset}
      <div
        class="pointer-events-none absolute inset-0 flex items-center justify-center"
        style:transform={`translate3d(calc(-100% - 24px + ${carouselX}px), 0, 0)`}
      >
        <img
          src={getAssetUrls(previousAsset, sharedLink).thumbnail}
          alt=""
          class="max-h-full max-w-full object-contain select-none"
          draggable={false}
        />
      </div>
    {/if}

    {#if Math.abs(carouselX) > 0.5 && nextAsset}
      <div
        class="pointer-events-none absolute inset-0 flex items-center justify-center"
        style:transform={`translate3d(calc(100% + 24px + ${carouselX}px), 0, 0)`}
      >
        <img
          src={getAssetUrls(nextAsset, sharedLink).thumbnail}
          alt=""
          class="max-h-full max-w-full object-contain select-none"
          draggable={false}
        />
      </div>
    {/if}

    <div
      class="size-full"
      style:transform={stageMotion.transform}
      style:clip-path={stageMotion.clipPath}
      style:will-change={stageMotion.willChange}
      style:opacity={fallbackFadeOut ? 0 : undefined}
      style:transition={fallbackFadeOut && isReducedMotion()
        ? `opacity ${MOTION_TOKENS.durations.reducedFade}ms linear`
        : undefined}
    >
      {#if viewerKind === 'StackVideoViewer'}
        <VideoWrapperViewer
          asset={previewStackedAsset!}
          cacheKey={previewStackedAsset!.thumbhash}
          projectionType={previewStackedAsset!.exifInfo?.projectionType}
          loopVideo={true}
          onPreviousAsset={() => navigateAsset('previous')}
          onNextAsset={() => navigateAsset('next')}
          onClose={closeViewer}
          onVideoEnded={() => navigateAsset()}
          onVideoStarted={handleVideoStarted}
          playOriginalVideo={isPlayingOriginalVideo}
        />
      {:else if viewerKind === 'LiveVideoViewer'}
        <VideoWrapperViewer
          {asset}
          assetId={asset.livePhotoVideoId!}
          cacheKey={asset.thumbhash}
          projectionType={asset.exifInfo?.projectionType}
          loopVideo={$slideshowState !== SlideshowState.PlaySlideshow}
          onPreviousAsset={() => navigateAsset('previous')}
          onNextAsset={() => navigateAsset('next')}
          onVideoEnded={() => (assetViewerManager.isPlayingMotionPhoto = false)}
          playOriginalVideo={isPlayingOriginalVideo}
        />
      {:else if viewerKind === 'ImagePanaramaViewer'}
        <ImagePanoramaViewer {asset} {ocrData} />
      {:else if viewerKind === 'CropArea'}
        <CropArea {asset} />
      {:else if viewerKind === 'PhotoViewer'}
        <PhotoViewer cursor={{ ...cursor, current: asset }} {sharedLink} {ocrData} {assetFaces} />
      {:else if viewerKind === 'VideoViewer'}
        <VideoWrapperViewer
          {asset}
          cacheKey={asset.thumbhash}
          projectionType={asset.exifInfo?.projectionType}
          loopVideo={$slideshowState !== SlideshowState.PlaySlideshow}
          extendedControls
          onPreviousAsset={() => navigateAsset('previous')}
          onNextAsset={() => navigateAsset('next')}
          onClose={closeViewer}
          onVideoEnded={() => navigateAsset()}
          onVideoStarted={handleVideoStarted}
          playOriginalVideo={isPlayingOriginalVideo}
        />
      {/if}
    </div>

    {#if showActivityStatus}
      <div class="absolute inset-e-0 bottom-0 me-8 mb-20">
        <ActivityStatus
          disabled={!album?.isActivityEnabled}
          isLiked={myLike}
          numberOfComments={commentCount}
          numberOfLikes={likeCount}
          onFavorite={handleFavorite}
        />
      </div>
    {/if}

    {#if showOcrButton}
      <div class="absolute inset-e-0 bottom-0 me-6 mb-6 drop-shadow-[0_0_1px_rgba(0,0,0,0.4)]">
        <OcrButton />
      </div>
    {/if}

    {#if $slideshowState !== SlideshowState.None}
      <SlideshowMetadataOverlay {asset} />
    {/if}
  </div>

  {#if $slideshowState === SlideshowState.None && showNavigation && !assetViewerManager.isShowEditor && !assetViewerManager.isFaceEditMode && nextAsset}
    <div
      class="col-span-1 col-start-4 row-span-full row-start-1 my-auto justify-self-end transition-opacity duration-150"
      style:opacity={chromeOpacity}
    >
      <NextAssetAction onNextAsset={() => navigateAsset('next')} />
    </div>
  {/if}

  {#if showDetailPanel || assetViewerManager.isShowEditor}
    <div
      transition:fly={{ duration: 150 }}
      data-testid="detail-panel"
      class={[
        'row-span-4 row-start-1 overflow-y-auto bg-light transition-all dark:border-l dark:border-s-immich-dark-gray',
        showDetailPanel ? 'w-90' : 'w-100',
      ]}
      translate="yes"
    >
      {#if showDetailPanel}
        <DetailPanel {asset} {assetFaces} currentAlbum={album} />
      {:else if assetViewerManager.isShowEditor}
        <EditorPanel {asset} onClose={closeEditor} />
      {/if}
    </div>
  {/if}

  {#if stack && withStacked && !assetViewerManager.isShowEditor && $slideshowState === SlideshowState.None}
    <div data-testid="stack-slideshow" class="absolute bottom-0 col-span-4 col-start-1 w-fit max-w-full">
      <div class="no-wrap horizontal-scrollbar relative flex flex-row overflow-x-auto overflow-y-hidden">
        {#each stack.assets as stackedAsset (stackedAsset.id)}
          <div
            class={['relative inline-block px-1 pb-2 transition-all']}
            style:bottom={stackedAsset.id === asset.id ? '0' : '-10px'}
          >
            <Thumbnail
              imageClass={stackedAsset.id === asset.id ? 'border-2 border-white' : 'brightness-70'}
              brokenAssetClass="text-xs"
              asset={toTimelineAsset(stackedAsset)}
              onClick={() => {
                showStackedAsset(stackedAsset);
                previewStackedAsset = undefined;
              }}
              onMouseEvent={({ isMouseOver }) => handleStackedAssetMouseEvent(isMouseOver, stackedAsset)}
              readonly
              thumbnailSize={stackedAsset.id === asset.id ? stackSelectedThumbnailSize : stackThumbnailSize}
              showStackedIcon={false}
              disableLinkMouseOver
            />

            {#if stackedAsset.id === asset.id}
              <div class="flex w-full place-content-center place-items-center">
                <div class="mt-0.5 flex size-2 rounded-full bg-white"></div>
              </div>
            {/if}
          </div>
        {/each}
      </div>
    </div>
  {/if}

  {#if isShared && album && assetViewerManager.isShowActivityPanel && authManager.authenticated}
    <div
      transition:fly={{ duration: 150 }}
      id="activity-panel"
      class="row-span-5 row-start-1 w-90 overflow-y-auto transition-all md:w-115 dark:border-l dark:border-s-immich-dark-gray"
      translate="yes"
    >
      <ActivityViewer
        disabled={!album.isActivityEnabled}
        assetType={asset.type}
        albumUsers={album.albumUsers}
        albumId={album.id}
        assetId={asset.id}
      />
    </div>
  {/if}
</section>

<style>
  #immich-asset-viewer {
    contain: layout;
  }

  .horizontal-scrollbar::-webkit-scrollbar {
    width: 8px;
    height: 10px;
  }

  /* Track */
  .horizontal-scrollbar::-webkit-scrollbar-track {
    background: #000000;
    border-radius: 16px;
  }

  /* Handle */
  .horizontal-scrollbar::-webkit-scrollbar-thumb {
    background: rgba(159, 159, 159, 0.408);
    border-radius: 16px;
  }

  /* Handle on hover */
  .horizontal-scrollbar::-webkit-scrollbar-thumb:hover {
    background: #adcbfa;
    border-radius: 16px;
  }
</style>
