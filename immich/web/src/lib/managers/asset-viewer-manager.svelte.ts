import { authManager } from '#lib/managers/auth-manager.svelte.ts';
import { userPreferencesManager } from '#lib/managers/user-preferences-manager.svelte.ts';
import { MOTION_TOKENS, createSpringAnimator, prefersReducedMotion, type SpringAnimator } from '#lib/motion/index.ts';
import { getAssetInfoQuery } from '#lib/queries/asset.query.ts';
import { queryClient } from '#lib/queries/client.ts';
import type { ImageLoaderStatus } from '#lib/utils/adaptive-image-loader.svelte.ts';
import { canCopyImageToClipboard } from '#lib/utils/asset-utils.ts';
import { BaseEventManager } from '#lib/utils/base-event-manager.svelte.ts';
import type { AssetGridRouteSearchParams } from '#lib/utils/navigation.ts';
import { type AssetResponseDto } from '@immich/sdk';
import type { ZoomImageWheelState } from '@zoom-image/core';

export type TransitionOriginRect = {
  assetId: string;
  left: number;
  top: number;
  width: number;
  height: number;
  borderRadius: number;
  src?: string;
};

export interface Faces {
  id: string;
  imageHeight: number;
  imageWidth: number;
  boundingBoxX1: number;
  boundingBoxX2: number;
  boundingBoxY1: number;
  boundingBoxY2: number;
}

const createDefaultZoomState = (): ZoomImageWheelState => ({
  currentRotation: 0,
  currentZoom: 1,
  enable: true,
  currentPositionX: 0,
  currentPositionY: 0,
});

export type FocalZoomStepPayload = {
  targetZoom: number;
  focalX: number;
  focalY: number;
};

export type Events = {
  Zoom: [];
  ZoomChange: [ZoomImageWheelState];
  FocalZoomStep: [FocalZoomStepPayload];
  Copy: [];
  FaceEditModeChange: [boolean];
  AssetLeave: [{ asset: AssetResponseDto; reason: 'trash' | 'delete' | 'archive' | 'lock' | 'unlock' }];
  AssetReturn: [AssetResponseDto];
};

class AssetViewerManager extends BaseEventManager<Events> {
  #zoomState = $state(createDefaultZoomState());

  imgRef = $state<HTMLImageElement | undefined>();
  imageLoaderStatus = $state<ImageLoaderStatus | undefined>();
  #isImageLoading = $derived.by(() => {
    const quality = this.imageLoaderStatus?.quality;
    if (!quality || this.imageLoaderStatus?.hasError) {
      return false;
    }
    const previewOrOriginalReady = quality.preview === 'success' || quality.original === 'success';
    const loadingOriginal = this.zoom > 1 && quality.original !== 'success';
    return !previewOrOriginalReady || loadingOriginal;
  });
  isShowActivityPanel = $state(false);
  isPlayingMotionPhoto = $state(false);
  isShowEditor = $state(false);
  #isFaceEditMode = $state(false);
  #isEditFacesPanelOpen = $state(false);
  #viewingAssetStoreState = $state<AssetResponseDto>();
  #viewState = $state<boolean>(false);
  #highlightedFaces = $state<Faces[]>([]);
  #showingHiddenPeople = $state(false);
  gridScrollTarget = $state<AssetGridRouteSearchParams | null | undefined>();
  transitionOrigin = $state<TransitionOriginRect | null>(null);
  hiddenGridAssetId = $state<string | null>(null);
  #prepareGridTargetResolver: ((assetId: string) => Promise<TransitionOriginRect | null>) | null = null;
  #zoomSpring: SpringAnimator | null = null;

  get asset() {
    return this.#viewingAssetStoreState;
  }

  get isViewing() {
    return this.#viewState;
  }

  get isImageLoading() {
    return this.#isImageLoading;
  }

  get isShowDetailPanel() {
    return userPreferencesManager.showDetailPanel;
  }

  get isShowAssetPath() {
    return userPreferencesManager.showAssetPath;
  }

  get isFaceEditMode() {
    return this.#isFaceEditMode;
  }

  get isEditFacesPanelOpen() {
    return this.#isEditFacesPanelOpen;
  }

  get zoomState() {
    return this.#zoomState;
  }

  set zoomState(state: ZoomImageWheelState) {
    this.#zoomState = state;
    this.emit('ZoomChange', state);
  }

  get zoom() {
    return this.#zoomState.currentZoom;
  }

  set zoom(zoom: number) {
    this.cancelZoomAnimation();
    this.zoomState = { ...this.zoomState, currentZoom: zoom };
  }

  canZoomIn() {
    return this.hasListeners('Zoom') && this.zoom <= 1;
  }

  canZoomOut() {
    return this.hasListeners('Zoom') && this.zoom > 1;
  }

  canCopyImage() {
    return canCopyImageToClipboard() && !!assetViewerManager.imgRef;
  }

  private set isShowDetailPanel(value: boolean) {
    userPreferencesManager.showDetailPanel = value;
  }

  private set isShowAssetPath(value: boolean) {
    userPreferencesManager.showAssetPath = value;
  }

  onZoomChange(state: ZoomImageWheelState) {
    // bypass event emitter to avoid loop
    this.#zoomState = state;
  }

  cancelZoomAnimation() {
    this.#zoomSpring?.stop();
    this.#zoomSpring = null;
  }

  animatedZoom(targetZoom: number, focalPoint?: { x: number; y: number; width: number; height: number }) {
    this.cancelZoomAnimation();

    const startZoom = this.#zoomState.currentZoom;

    const applyStep = (nextZoom: number) => {
      if (targetZoom > 1 && focalPoint && focalPoint.width > 0 && focalPoint.height > 0) {
        this.emit('FocalZoomStep', { targetZoom: nextZoom, focalX: focalPoint.x, focalY: focalPoint.y });
      } else {
        this.zoomState = { ...this.#zoomState, currentZoom: nextZoom };
      }
    };

    if (prefersReducedMotion()) {
      applyStep(targetZoom);
      return;
    }

    const spring = createSpringAnimator({
      initialValue: 0,
      config: MOTION_TOKENS.springs.gesture,
      onUpdate: (t) => {
        const nextZoom = Math.max(1, startZoom + (targetZoom - startZoom) * t);
        applyStep(nextZoom);
      },
      onComplete: () => {
        if (this.#zoomSpring === spring) {
          this.#zoomSpring = null;
        }
      },
    });
    this.#zoomSpring = spring;
    spring.setTarget(1);
  }

  resetZoomState() {
    this.cancelZoomAnimation();
    this.zoomState = createDefaultZoomState();
  }

  toggleActivityPanel() {
    this.closeDetailPanel();
    this.isShowActivityPanel = !this.isShowActivityPanel;
  }

  closeActivityPanel() {
    this.isShowActivityPanel = false;
  }

  toggleAssetPath() {
    this.isShowAssetPath = !this.isShowAssetPath;
  }

  toggleDetailPanel() {
    this.closeActivityPanel();
    this.isShowDetailPanel = !this.isShowDetailPanel;
  }

  closeDetailPanel() {
    this.isShowDetailPanel = false;
  }

  openEditor() {
    this.closeActivityPanel();
    this.isShowEditor = true;
  }

  closeEditor() {
    this.isShowEditor = false;
  }

  toggleFaceEditMode() {
    this.#isFaceEditMode = !this.#isFaceEditMode;
    this.emit('FaceEditModeChange', this.#isFaceEditMode);
  }

  closeFaceEditMode() {
    if (this.#isFaceEditMode) {
      this.emit('FaceEditModeChange', false);
    }
    this.#isFaceEditMode = false;
  }

  openEditFacesPanel() {
    this.#isEditFacesPanelOpen = true;
  }

  closeEditFacesPanel() {
    this.#isEditFacesPanelOpen = false;
  }

  resetPanelState() {
    this.closeEditor();
    this.closeFaceEditMode();
    this.closeEditFacesPanel();
  }

  get highlightedFaces() {
    return this.#highlightedFaces;
  }

  setHighlightedFaces(faces: Faces[]) {
    this.#highlightedFaces = faces;
  }

  clearHighlightedFaces() {
    this.#highlightedFaces = [];
  }

  get isShowingHiddenPeople() {
    return this.#showingHiddenPeople;
  }

  toggleHiddenPeople() {
    this.#showingHiddenPeople = !this.#showingHiddenPeople;
  }

  hideHiddenPeople() {
    this.#showingHiddenPeople = false;
  }

  findAssetTileElement(assetId: string): HTMLElement | null {
    if (typeof document === 'undefined' || !assetId) {
      return null;
    }
    return document.querySelector<HTMLElement>(`[data-asset-id="${CSS.escape(assetId)}"]`);
  }

  captureTransitionOrigin(assetId: string, sourceElement?: HTMLElement | null): TransitionOriginRect | null {
    const element = sourceElement ?? this.findAssetTileElement(assetId);
    if (!element) {
      this.transitionOrigin = null;
      return null;
    }
    const rect = element.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) {
      this.transitionOrigin = null;
      return null;
    }
    const radiusContainer = element.querySelector<HTMLElement>('[data-asset]') ?? element;
    const borderRadius =
      Number(getComputedStyle(radiusContainer).borderRadius.replaceAll('px', '').split(' ', 1)[0]) || 0;
    const img = element.querySelector<HTMLImageElement>('img');
    const origin: TransitionOriginRect = {
      assetId,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      borderRadius,
      src: img?.currentSrc || img?.src || undefined,
    };
    this.transitionOrigin = origin;
    return origin;
  }

  resolveGridTargetRect(assetId: string): TransitionOriginRect | null {
    const element = this.findAssetTileElement(assetId);
    if (!element) {
      return null;
    }
    const rect = element.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) {
      return null;
    }
    const viewportHeight = typeof window === 'undefined' ? 0 : window.innerHeight;
    if (viewportHeight > 0 && (rect.bottom < -rect.height || rect.top > viewportHeight + rect.height)) {
      return null;
    }
    const radiusContainer = element.querySelector<HTMLElement>('[data-asset]') ?? element;
    const borderRadius =
      Number(getComputedStyle(radiusContainer).borderRadius.replaceAll('px', '').split(' ', 1)[0]) || 0;
    return {
      assetId,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      borderRadius,
    };
  }

  registerGridTargetResolver(resolver: ((assetId: string) => Promise<TransitionOriginRect | null>) | null) {
    this.#prepareGridTargetResolver = resolver;
  }

  async prepareReturnTargetRect(assetId: string): Promise<TransitionOriginRect | null> {
    if (this.#prepareGridTargetResolver) {
      const prepared = await this.#prepareGridTargetResolver(assetId);
      if (prepared) {
        return prepared;
      }
    }
    return this.resolveGridTargetRect(assetId);
  }

  clearTransitionState() {
    this.hiddenGridAssetId = null;
    this.transitionOrigin = null;
  }

  setAsset(asset: AssetResponseDto) {
    this.#viewingAssetStoreState = asset;
    this.#viewState = true;
  }

  async setAssetId(id: string): Promise<AssetResponseDto> {
    const asset = await queryClient.query(getAssetInfoQuery({ ...authManager.params, id }));
    this.setAsset(asset);
    return asset;
  }

  showAssetViewer(show: boolean) {
    this.#viewState = show;
    if (!show) {
      this.clearTransitionState();
    }
  }
}

export const assetViewerManager = new AssetViewerManager();
