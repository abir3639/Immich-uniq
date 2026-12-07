import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/services/imago_editor.service.dart';
import 'package:immich_mobile/infrastructure/repositories/imago_recipe.repository.dart';
import 'package:immich_mobile/providers/api.provider.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/infrastructure/asset.provider.dart';
import 'package:immich_mobile/providers/infrastructure/db.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/providers/infrastructure/storage.provider.dart';
import 'package:immich_mobile/repositories/upload.repository.dart';

final imagoRecipeRepositoryProvider = Provider<ImagoRecipeRepository>(
  (ref) => ImagoRecipeRepository(
    ref.watch(driftProvider),
    assetsApi: ref.watch(apiServiceProvider).assetsApi,
  ),
);

final imagoEditorServiceProvider = Provider<ImagoEditorService>(
  (ref) => ImagoEditorService(
    editorApi: ref.watch(imagoEditorApiProvider),
    recipeRepo: ref.watch(imagoRecipeRepositoryProvider),
    uploadRepo: ref.watch(uploadRepositoryProvider),
    storageRepo: ref.watch(storageRepositoryProvider),
    remoteAssetRepo: ref.watch(driftProvider).remoteAssetRepository,
    assetService: ref.watch(assetServiceProvider),
    backgroundSync: ref.watch(backgroundSyncProvider),
  ),
);
