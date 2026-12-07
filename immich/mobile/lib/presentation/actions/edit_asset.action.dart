import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/constants/enums.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/asset_edit.model.dart';
import 'package:immich_mobile/domain/services/imago_editor.service.dart';
import 'package:immich_mobile/extensions/platform_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/presentation/actions/action.dart';
import 'package:immich_mobile/presentation/pages/edit/editor.provider.dart';
import 'package:immich_mobile/presentation/widgets/images/image_provider.dart';
import 'package:immich_mobile/providers/imago_editor.provider.dart';
import 'package:immich_mobile/providers/infrastructure/asset.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/providers/websocket.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/utils/error_handler.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';

final _stateProvider = Provider.family.autoDispose<BaseAsset?, ActionSource>((ref, source) {
  if (!CurrentPlatform.isAndroid) {
    final assets = ref.watch(ownedAssetsActionProvider(source));
    return assets.where((asset) => asset.isEditable).singleOrNull;
  }

  final selected = ref.watch(assetsActionProvider(source));
  if (selected.length != 1) {
    return null;
  }
  final asset = selected.single;
  if (asset is RemoteAsset) {
    final ownerId = ref.watch(authUserProvider).id;
    return asset.ownerId == ownerId && asset.isEditable ? asset : null;
  }
  if (asset is LocalAsset) {
    return asset.isImage && !asset.isMotionPhoto && !asset.isAnimatedImage ? asset : null;
  }
  return null;
}, dependencies: [ownedAssetsActionProvider, assetsActionProvider]);

class EditAssetAction extends AssetActionBuilder {
  const EditAssetAction({required super.source});

  @override
  ActionItem? create(BuildContext context, WidgetRef ref) {
    if (!ref.watch(_stateProvider(source).select((asset) => asset != null))) {
      return null;
    }

    return .new(icon: Icons.tune, label: context.t.edit, onAction: () => _edit(context, ref));
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final asset = ref.read(_stateProvider(source));
    if (asset == null) {
      return;
    }

    if (CurrentPlatform.isAndroid) {
      await _editWithImago(context, ref, asset);
      return;
    }

    if (asset is! RemoteAsset) {
      return;
    }

    try {
      // TODO(shenlong): Move all EXIF and Apply Edits logic onto the Route
      final repository = ref.read(driftProvider).remoteAssetRepository;
      final (edits, exif) = await (repository.getAssetEdits(asset.id), repository.watchExif(asset.id).first).wait;
      if (exif == null || !context.mounted) {
        return;
      }

      ref.read(editorStateProvider.notifier).init(edits, exif);
      unawaited(
        context.pushRoute(
          EditImageRoute(
            image: Image(image: getFullImageProvider(asset, edited: false)),
            applyEdits: (newEdits) => applyEdits(ref, asset.id, newEdits),
          ),
        ),
      );
    } catch (error, stack) {
      handleError(error, stack: stack, description: "Failed to open the editor for the asset");
    }
  }

  Future<void> _editWithImago(BuildContext context, WidgetRef ref, BaseAsset asset) async {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    OverlayEntry? stagingPill;
    Timer? pillDelay;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      pillDelay = Timer(const Duration(milliseconds: 180), () {
        if (!context.mounted) {
          return;
        }
        stagingPill = OverlayEntry(
          builder: (overlayContext) => IgnorePointer(
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 96),
                  child: Material(
                    color: Colors.transparent,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: const BorderRadius.all(Radius.circular(24)),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 10,
                          children: [
                            const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            ),
                            Text(
                              context.t.loading,
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        overlay.insert(stagingPill!);
      });
    }

    try {
      final outcome = await ref.read(imagoEditorServiceProvider).editAsset(
        asset: asset,
        darkMode: isDarkMode,
      );
      if (!context.mounted) {
        return;
      }
      switch (outcome.status) {
        case ImagoEditOutcomeStatus.exportedAndStacked:
        case ImagoEditOutcomeStatus.exportedStandalone:
          if (outcome.message != null) {
            ImmichToast.show(context: context, msg: outcome.message!, toastType: ToastType.success);
          }
        case ImagoEditOutcomeStatus.queuedOffline:
        case ImagoEditOutcomeStatus.duplicateSkipped:
          if (outcome.message != null) {
            ImmichToast.show(context: context, msg: outcome.message!, toastType: ToastType.info);
          }
        case ImagoEditOutcomeStatus.error:
          if (outcome.message != null) {
            ImmichToast.show(context: context, msg: outcome.message!, toastType: ToastType.error);
          }
        case ImagoEditOutcomeStatus.recipeSaved:
        case ImagoEditOutcomeStatus.recipeCleared:
        case ImagoEditOutcomeStatus.cancelled:
          break;
      }
    } catch (error, stack) {
      handleError(error, stack: stack, description: "Failed to open IMAGO editor");
    } finally {
      pillDelay?.cancel();
      stagingPill?.remove();
    }
  }
}

@visibleForTesting
Future<void> applyEdits(WidgetRef ref, String remoteId, List<AssetEdit> edits) async {
  final websocket = ref.read(websocketProvider.notifier);

  bool isCurrentId(dynamic data) => data is Map && (data['asset'] as Map?)?['id'] == remoteId;
  await ref.read(assetServiceProvider).applyEdits(remoteId, edits);
  await Future.any([
    websocket.waitForEvent('AssetEditReadyV1', isCurrentId, const .new(seconds: 10)),
    websocket.waitForEvent('AssetEditReadyV2', isCurrentId, const .new(seconds: 10)),
  ]).catchError((_) {});
}
