import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/exif.model.dart';
import 'package:immich_mobile/domain/models/store.model.dart';
import 'package:immich_mobile/domain/services/asset.service.dart';
import 'package:immich_mobile/domain/utils/background_sync.dart';
import 'package:immich_mobile/entities/store.entity.dart';
import 'package:immich_mobile/infrastructure/repositories/imago_recipe.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/network.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/remote_asset.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/storage.repository.dart';
import 'package:immich_mobile/platform/imago_editor_api.g.dart';
import 'package:immich_mobile/repositories/upload.repository.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum ImagoEditOutcomeStatus {
  exportedAndStacked,
  exportedStandalone,
  queuedOffline,
  duplicateSkipped,
  recipeSaved,
  recipeCleared,
  cancelled,
  error,
}

class ImagoEditOutcome {
  final ImagoEditOutcomeStatus status;
  final String? message;
  final String? uploadedRemoteId;

  const ImagoEditOutcome({
    required this.status,
    this.message,
    this.uploadedRemoteId,
  });
}

class ImagoEditorService {
  static const int maxOriginalCacheBytes = 256 * 1024 * 1024;
  static const String _originalsDirName = 'imago_originals';
  static const String _pendingUploadsDirName = 'imago_pending_uploads';

  final ImagoEditorHostApi _editorApi;
  final ImagoRecipeRepository _recipeRepo;
  final UploadRepository _uploadRepo;
  final StorageRepository _storageRepo;
  final RemoteAssetRepository _remoteAssetRepo;
  final AssetService _assetService;
  final BackgroundSyncManager _backgroundSync;
  final Future<Directory> Function() _getTempDir;
  final Future<Directory> Function() _getSupportDir;
  final http.Client Function() _httpClientFactory;
  final String? Function() _serverEndpointProvider;
  final String? Function() _accessTokenProvider;
  final String? Function() _userIdProvider;
  final String Function() _deviceIdProvider;
  final Logger _logger = Logger('ImagoEditorService');

  ImagoEditorService({
    required ImagoEditorHostApi editorApi,
    required ImagoRecipeRepository recipeRepo,
    required UploadRepository uploadRepo,
    required StorageRepository storageRepo,
    required RemoteAssetRepository remoteAssetRepo,
    required AssetService assetService,
    required BackgroundSyncManager backgroundSync,
    Future<Directory> Function()? getTempDir,
    Future<Directory> Function()? getSupportDir,
    http.Client Function()? httpClientFactory,
    String? Function()? serverEndpointProvider,
    String? Function()? accessTokenProvider,
    String? Function()? userIdProvider,
    String Function()? deviceIdProvider,
  }) : _editorApi = editorApi,
       _recipeRepo = recipeRepo,
       _uploadRepo = uploadRepo,
       _storageRepo = storageRepo,
       _remoteAssetRepo = remoteAssetRepo,
       _assetService = assetService,
       _backgroundSync = backgroundSync,
       _getTempDir = getTempDir ?? getTemporaryDirectory,
       _getSupportDir = getSupportDir ?? getApplicationSupportDirectory,
       _httpClientFactory = httpClientFactory ?? (() => NetworkRepository.client),
       _serverEndpointProvider = serverEndpointProvider ?? (() => Store.tryGet(StoreKey.serverEndpoint)),
       _accessTokenProvider = accessTokenProvider ?? (() => Store.tryGet(StoreKey.accessToken)),
       _userIdProvider = userIdProvider ?? (() => Store.tryGet(StoreKey.currentUser)?.id),
       _deviceIdProvider = deviceIdProvider ?? (() => Store.get(StoreKey.deviceId));

  bool get _isAuthenticated {
    final endpoint = _serverEndpointProvider();
    final token = _accessTokenProvider();
    return endpoint != null && endpoint.isNotEmpty && token != null && token.isNotEmpty;
  }

  static String recipeKeyForAsset(BaseAsset asset) => asset.remoteId ?? 'local:${asset.id}';

  Future<ImagoEditOutcome> editAsset({
    required BaseAsset asset,
    required bool darkMode,
  }) async {
    BaseAsset targetAsset = asset;
    String recipeKey = recipeKeyForAsset(asset);
    ImagoRecipeRecord? existingRecipe = await _recipeRepo.getByAssetId(recipeKey);

    if (existingRecipe == null && asset.remoteId != null) {
      final derived = await _recipeRepo.getByDerivedAssetId(asset.remoteId!);
      if (derived != null) {
        existingRecipe = derived;
        recipeKey = derived.assetId;
        if (!derived.assetId.startsWith('local:')) {
          final originalRemote = await _remoteAssetRepo.get(derived.assetId);
          if (originalRemote != null) {
            targetAsset = originalRemote;
          }
        }
      }
    }

    final stagedOriginal = await _stageOriginalFile(targetAsset);
    if (stagedOriginal == null) {
      return const ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.error,
        message: 'Unable to download or read the original photo file',
      );
    }

    ExifInfo? exif;
    if (targetAsset.remoteId != null) {
      try {
        exif = await _remoteAssetRepo.watchExif(targetAsset.remoteId!).first.timeout(const Duration(seconds: 2));
      } catch (_) {
        exif = null;
      }
    }

    final response = await _editorApi.openEditor(
      ImagoEditRequest(
        assetId: recipeKey,
        originalFilePath: stagedOriginal.path,
        fileName: targetAsset.name,
        checksum: targetAsset.checksum ?? '',
        fileCreatedAt: targetAsset.createdAt.toUtc().toIso8601String(),
        initialRecipeJson: existingRecipe?.recipeJson,
        darkMode: darkMode,
        canUploadToImmich: _isAuthenticated,
        originalWidth: exif?.width ?? targetAsset.width,
        originalHeight: exif?.height ?? targetAsset.height,
        exifOrientation: exif?.orientation,
      ),
    );

    return _handleEditorResponse(
      targetAsset: targetAsset,
      recipeKey: recipeKey,
      existingRecipe: existingRecipe,
      response: response,
    );
  }

  Future<ImagoEditOutcome> _handleEditorResponse({
    required BaseAsset targetAsset,
    required String recipeKey,
    required ImagoRecipeRecord? existingRecipe,
    required ImagoEditResponse response,
  }) async {
    switch (response.status) {
      case 'cancelled':
        return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.cancelled);
      case 'error':
        await _cleanupFileIfPresent(response.exportedJpegPath);
        return ImagoEditOutcome(
          status: ImagoEditOutcomeStatus.error,
          message: response.errorMessage ?? 'Editor returned an error',
        );
      case 'recipe_saved':
        return _handleRecipeSaved(
          remoteId: targetAsset.remoteId,
          recipeKey: recipeKey,
          existingRecipe: existingRecipe,
          response: response,
        );
      case 'exported':
        return _handleExported(
          targetAsset: targetAsset,
          recipeKey: recipeKey,
          existingRecipe: existingRecipe,
          response: response,
        );
      default:
        await _cleanupFileIfPresent(response.exportedJpegPath);
        return ImagoEditOutcome(
          status: ImagoEditOutcomeStatus.error,
          message: 'Unknown editor response status: ${response.status}',
        );
    }
  }

  Future<ImagoEditOutcome> _handleRecipeSaved({
    required String? remoteId,
    required String recipeKey,
    required ImagoRecipeRecord? existingRecipe,
    required ImagoEditResponse response,
  }) async {
    if (response.recipeCleared) {
      await _recipeRepo.deleteByAssetId(recipeKey);
      if (remoteId != null && _isAuthenticated) {
        await _recipeRepo.deleteRecipeFromServer(remoteId);
      }
      return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.recipeCleared);
    }

    final recipeJson = response.recipeJson;
    if (recipeJson == null || recipeJson.isEmpty) {
      return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.cancelled);
    }

    final updatedRecord = ImagoRecipeRecord(
      assetId: recipeKey,
      recipeJson: recipeJson,
      lookFingerprint: response.lookFingerprint ?? '',
      exportedLook: existingRecipe?.exportedLook,
      derivedAssetId: existingRecipe?.derivedAssetId,
      updatedAt: DateTime.now().toUtc(),
      pendingSync: true,
    );
    await _recipeRepo.upsert(updatedRecord);
    if (remoteId != null && _isAuthenticated) {
      await _recipeRepo.syncRecipeToServer(remoteId, updatedRecord);
    }
    return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.recipeSaved);
  }

  Future<ImagoEditOutcome> _handleExported({
    required BaseAsset targetAsset,
    required String recipeKey,
    required ImagoRecipeRecord? existingRecipe,
    required ImagoEditResponse response,
  }) async {
    final jpegPath = response.exportedJpegPath;
    if (jpegPath == null || jpegPath.isEmpty) {
      return const ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.error,
        message: 'Export finished without an output JPEG file',
      );
    }
    final exportedFile = File(jpegPath);
    if (!await exportedFile.exists()) {
      return const ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.error,
        message: 'Exported JPEG file was removed before upload',
      );
    }

    final lookFingerprint = response.lookFingerprint ?? '';
    final recipeJson = response.recipeJson;
    if (recipeJson != null && recipeJson.isNotEmpty) {
      final savedRecord = ImagoRecipeRecord(
        assetId: recipeKey,
        recipeJson: recipeJson,
        lookFingerprint: lookFingerprint,
        exportedLook: existingRecipe?.exportedLook,
        derivedAssetId: existingRecipe?.derivedAssetId,
        updatedAt: DateTime.now().toUtc(),
        pendingSync: true,
      );
      await _recipeRepo.upsert(savedRecord);
      if (targetAsset.remoteId != null && _isAuthenticated) {
        await _recipeRepo.syncRecipeToServer(targetAsset.remoteId!, savedRecord);
      }
    }

    if (lookFingerprint.isNotEmpty &&
        existingRecipe?.exportedLook == lookFingerprint &&
        existingRecipe?.derivedAssetId != null) {
      await _cleanupFileIfPresent(jpegPath);
      return ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.duplicateSkipped,
        uploadedRemoteId: existingRecipe!.derivedAssetId,
        message: 'Identical edit already uploaded to Immich',
      );
    }

    final supportDir = await _getSupportDir();
    final pendingRoot = Directory(p.join(supportDir.path, _pendingUploadsDirName));
    await pendingRoot.create(recursive: true);

    final sessionId = '${DateTime.now().microsecondsSinceEpoch}';
    final sessionDir = Directory(p.join(pendingRoot.path, sessionId));
    await sessionDir.create(recursive: true);

    final persistedJpeg = File(p.join(sessionDir.path, 'edited.jpg'));
    await exportedFile.copy(persistedJpeg.path);
    await _cleanupFileIfPresent(jpegPath);

    final checksumBase64 = await computeFileSha1Base64(persistedJpeg);
    final shortLook = lookFingerprint.length >= 12 ? lookFingerprint.substring(0, 12) : sessionId;
    final cleanBaseId = recipeKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final deviceAssetId = 'imago-edit-$cleanBaseId-$shortLook';
    final fileName = response.exportedFileName?.isNotEmpty == true
        ? response.exportedFileName!
        : _fallbackExportFileName(targetAsset.name);

    final manifest = <String, Object?>{
      'recipeKey': recipeKey,
      'remoteOriginalId': targetAsset.remoteId,
      'deviceAssetId': deviceAssetId,
      'fileName': fileName,
      'fileCreatedAt': targetAsset.createdAt.toUtc().toIso8601String(),
      'fileModifiedAt': targetAsset.updatedAt.toUtc().toIso8601String(),
      'checksumBase64': checksumBase64,
      'lookFingerprint': lookFingerprint,
    };
    final manifestFile = File(p.join(sessionDir.path, 'manifest.json'));
    await manifestFile.writeAsString(jsonEncode(manifest));

    if (!_isAuthenticated) {
      return const ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.queuedOffline,
        message: 'Edited photo queued for upload once connected to Immich',
      );
    }

    return _processPendingSessionDir(sessionDir);
  }

  Future<ImagoEditOutcome> _processPendingSessionDir(Directory sessionDir) async {
    final manifestFile = File(p.join(sessionDir.path, 'manifest.json'));
    final jpegFile = File(p.join(sessionDir.path, 'edited.jpg'));
    if (!await manifestFile.exists() || !await jpegFile.exists()) {
      await _deleteDirSafely(sessionDir);
      return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.error, message: 'Corrupt pending upload entry');
    }

    final Map<String, dynamic> manifest;
    try {
      manifest = jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      await _deleteDirSafely(sessionDir);
      return const ImagoEditOutcome(status: ImagoEditOutcomeStatus.error, message: 'Invalid pending upload manifest');
    }

    final recipeKey = manifest['recipeKey'] as String;
    final remoteOriginalId = manifest['remoteOriginalId'] as String?;
    final deviceAssetId = manifest['deviceAssetId'] as String;
    final fileName = manifest['fileName'] as String;
    final fileCreatedAt = manifest['fileCreatedAt'] as String;
    final fileModifiedAt = manifest['fileModifiedAt'] as String;
    final checksumBase64 = manifest['checksumBase64'] as String;
    final lookFingerprint = manifest['lookFingerprint'] as String? ?? '';

    final uploadResult = await _uploadRepo.uploadFile(
      file: jpegFile,
      originalFileName: fileName,
      fields: {
        'deviceAssetId': deviceAssetId,
        'deviceId': _deviceIdProvider(),
        'fileCreatedAt': fileCreatedAt,
        'fileModifiedAt': fileModifiedAt,
        'isFavorite': 'false',
        'duration': '0',
      },
      headers: {'x-immich-checksum': checksumBase64},
      cancelToken: null,
      logContext: 'imago[$recipeKey]',
    );

    if (!uploadResult.isSuccess || uploadResult.remoteAssetId == null) {
      _logger.warning('IMAGO upload queued offline/retryable for $recipeKey (${uploadResult.statusCode})');
      return ImagoEditOutcome(
        status: ImagoEditOutcomeStatus.queuedOffline,
        message: uploadResult.errorMessage ?? 'Upload queued for retry when online',
      );
    }

    final newRemoteId = uploadResult.remoteAssetId!;
    bool stacked = false;
    final userId = _userIdProvider();
    if (remoteOriginalId != null && userId != null && userId.isNotEmpty) {
      try {
        final stackIds = await resolveStackAssetIds(remoteOriginalId, newRemoteId);
        await _assetService.stack(userId, stackIds);
        stacked = true;
      } catch (error) {
        _logger.warning('Stacking failed for $newRemoteId onto $remoteOriginalId: ${error.runtimeType}');
      }
    }

    final existing = await _recipeRepo.getByAssetId(recipeKey);
    if (existing != null) {
      final updated = existing.copyWith(
        derivedAssetId: newRemoteId,
        exportedLook: lookFingerprint,
        updatedAt: DateTime.now().toUtc(),
        pendingSync: true,
      );
      await _recipeRepo.upsert(updated);
      if (remoteOriginalId != null) {
        await _recipeRepo.syncRecipeToServer(remoteOriginalId, updated);
      }
    }

    await _deleteDirSafely(sessionDir);
    unawaited(_backgroundSync.syncRemote(enqueue: true));

    return ImagoEditOutcome(
      status: stacked ? ImagoEditOutcomeStatus.exportedAndStacked : ImagoEditOutcomeStatus.exportedStandalone,
      uploadedRemoteId: newRemoteId,
      message: stacked ? 'Edited photo saved and stacked with original' : 'Edited photo uploaded to Immich',
    );
  }

  Future<void> retryPendingUploads() async {
    if (!_isAuthenticated) {
      return;
    }
    final supportDir = await _getSupportDir();
    final pendingRoot = Directory(p.join(supportDir.path, _pendingUploadsDirName));
    if (await pendingRoot.exists()) {
      final dirs = await pendingRoot.list().where((e) => e is Directory).cast<Directory>().toList();
      dirs.sort((a, b) => a.path.compareTo(b.path));
      for (final dir in dirs) {
        try {
          await _processPendingSessionDir(dir);
        } catch (error) {
          _logger.warning('Failed retrying pending IMAGO upload in ${dir.path}: ${error.runtimeType}');
        }
      }
    }

    final pendingRecipes = await _recipeRepo.getPendingSync();
    for (final record in pendingRecipes) {
      if (!record.assetId.startsWith('local:')) {
        await _recipeRepo.syncRecipeToServer(record.assetId, record);
      }
    }
  }

  @visibleForTesting
  Future<List<String>> resolveStackAssetIds(String originalRemoteId, String newRemoteId) async {
    final original = await _remoteAssetRepo.get(originalRemoteId);
    final stackId = original?.stackId;
    if (stackId == null) {
      return [newRemoteId, originalRemoteId];
    }
    final primaryId = await _remoteAssetRepo.getStackPrimaryAssetId(stackId);
    if (primaryId == null || primaryId == originalRemoteId) {
      return [newRemoteId, originalRemoteId];
    }
    return [newRemoteId, primaryId, originalRemoteId];
  }

  @visibleForTesting
  static Future<String> computeFileSha1Base64(File file) async {
    final digest = await sha1.bind(file.openRead()).first;
    return base64Encode(digest.bytes);
  }

  @visibleForTesting
  static Future<void> evictOriginalCacheIfNeeded(
    Directory cacheDir, {
    int maxBytes = maxOriginalCacheBytes,
  }) async {
    if (!await cacheDir.exists()) {
      return;
    }
    final files = <File>[];
    final modified = <String, DateTime>{};
    final sizes = <String, int>{};
    int totalBytes = 0;

    await for (final entity in cacheDir.list(followLinks: false)) {
      if (entity is! File || entity.path.endsWith('.part')) {
        continue;
      }
      final stat = await entity.stat();
      files.add(entity);
      modified[entity.path] = stat.modified;
      sizes[entity.path] = stat.size;
      totalBytes += stat.size;
    }

    if (totalBytes <= maxBytes) {
      return;
    }
    files.sort((a, b) => modified[a.path]!.compareTo(modified[b.path]!));
    for (final file in files) {
      if (totalBytes <= maxBytes) {
        break;
      }
      final size = sizes[file.path] ?? 0;
      try {
        await file.delete();
        totalBytes -= size;
      } catch (_) {}
    }
  }

  Future<File?> _stageOriginalFile(BaseAsset asset) async {
    final tempDir = await _getTempDir();
    final originalsDir = Directory(p.join(tempDir.path, _originalsDirName));
    await originalsDir.create(recursive: true);

    final ext = p.extension(asset.name);
    final cacheKey = sha1.convert(utf8.encode(recipeKeyForAsset(asset))).toString();
    final targetFile = File(p.join(originalsDir.path, '$cacheKey$ext'));

    if (await targetFile.exists() && await targetFile.length() > 0) {
      await targetFile.setLastModified(DateTime.now().toUtc());
      return targetFile;
    }

    if (asset.localId != null) {
      final localFile = await _storageRepo.getFileForAsset(asset.localId!);
      if (localFile != null && await localFile.exists()) {
        final partFile = File('${targetFile.path}.part');
        await localFile.copy(partFile.path);
        await partFile.rename(targetFile.path);
        await evictOriginalCacheIfNeeded(originalsDir);
        return targetFile;
      }
    }

    final remoteId = asset.remoteId;
    final endpoint = _serverEndpointProvider();
    if (remoteId == null || endpoint == null || endpoint.isEmpty || !_isAuthenticated) {
      return null;
    }

    final normalizedEndpoint = endpoint.endsWith('/') ? endpoint.substring(0, endpoint.length - 1) : endpoint;
    final uri = Uri.parse('$normalizedEndpoint/assets/$remoteId/original?edited=false');
    final partFile = File('${targetFile.path}.part');
    IOSink? sink;
    try {
      final request = http.Request('GET', uri);
      final streamedResponse = await _httpClientFactory().send(request);
      if (streamedResponse.statusCode < 200 || streamedResponse.statusCode >= 300) {
        _logger.warning('Failed to download original for $remoteId: HTTP ${streamedResponse.statusCode}');
        return null;
      }
      sink = partFile.openWrite();
      await streamedResponse.stream.pipe(sink);
      await sink.flush();
      await sink.close();
      sink = null;
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await partFile.rename(targetFile.path);
      await evictOriginalCacheIfNeeded(originalsDir);
      return targetFile;
    } catch (error) {
      _logger.warning('Failed staging original for $remoteId: ${error.runtimeType}');
      try {
        await sink?.close();
      } catch (_) {}
      await _cleanupFileIfPresent(partFile.path);
      return null;
    }
  }

  static String _fallbackExportFileName(String originalName) {
    final stem = p.basenameWithoutExtension(originalName);
    return '${stem}_imago.jpg';
  }

  Future<void> _cleanupFileIfPresent(String? path) async {
    if (path == null || path.isEmpty) {
      return;
    }
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> _deleteDirSafely(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
