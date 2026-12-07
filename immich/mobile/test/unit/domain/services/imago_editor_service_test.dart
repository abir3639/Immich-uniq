import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/remote/asset.drift.dart';
import 'package:immich_mobile/data/db/main/table/remote/stack.drift.dart';
import 'package:immich_mobile/data/db/main/table/user/user.drift.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/services/asset.service.dart';
import 'package:immich_mobile/domain/services/imago_editor.service.dart';
import 'package:immich_mobile/domain/utils/background_sync.dart';
import 'package:immich_mobile/infrastructure/repositories/imago_recipe.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/remote_asset.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/storage.repository.dart';
import 'package:immich_mobile/platform/imago_editor_api.g.dart';
import 'package:immich_mobile/repositories/upload.repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart' hide AssetVisibility;
import 'package:path/path.dart' as p;

import '../../factories/remote_asset_factory.dart';

class _MockImagoEditorHostApi extends Mock implements ImagoEditorHostApi {}

class _MockUploadRepository extends Mock implements UploadRepository {}

class _MockStorageRepository extends Mock implements StorageRepository {}

class _MockAssetService extends Mock implements AssetService {}

class _MockBackgroundSyncManager extends Mock implements BackgroundSyncManager {}

class _MockAssetsApi extends Mock implements AssetsApi {}

void main() {
  late Directory rootDir;
  late Directory tempDir;
  late Directory supportDir;
  late Drift db;
  late _MockAssetsApi assetsApi;
  late ImagoRecipeRepository recipeRepo;
  late RemoteAssetRepository remoteAssetRepo;
  late _MockImagoEditorHostApi editorApi;
  late _MockUploadRepository uploadRepo;
  late _MockStorageRepository storageRepo;
  late _MockAssetService assetService;
  late _MockBackgroundSyncManager backgroundSync;
  late http.Client httpClient;
  String? endpoint;
  String? token;

  setUpAll(() {
    registerFallbackValue(File(''));
    registerFallbackValue(AssetMetadataUpsertDto(items: const []));
    registerFallbackValue(
      ImagoEditRequest(
        assetId: 'fallback',
        originalFilePath: '/tmp/fallback.jpg',
        fileName: 'fallback.jpg',
        checksum: '',
        fileCreatedAt: '2026-01-01T00:00:00.000Z',
        darkMode: false,
        canUploadToImmich: true,
      ),
    );
  });

  setUp(() async {
    rootDir = await Directory.systemTemp.createTemp('imago_service_test_');
    tempDir = await Directory(p.join(rootDir.path, 'tmp')).create(recursive: true);
    supportDir = await Directory(p.join(rootDir.path, 'support')).create(recursive: true);

    db = Drift(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    assetsApi = _MockAssetsApi();
    when(() => assetsApi.updateAssetMetadata(any(), any())).thenAnswer((_) async => const []);
    when(() => assetsApi.deleteAssetMetadata(any(), any())).thenAnswer((_) async {});

    recipeRepo = ImagoRecipeRepository(db, assetsApi: assetsApi);
    remoteAssetRepo = RemoteAssetRepository(db);
    editorApi = _MockImagoEditorHostApi();
    uploadRepo = _MockUploadRepository();
    storageRepo = _MockStorageRepository();
    assetService = _MockAssetService();
    backgroundSync = _MockBackgroundSyncManager();

    when(() => assetService.stack(any(), any())).thenAnswer((_) async {});
    when(() => backgroundSync.syncRemote(enqueue: any(named: 'enqueue'))).thenAnswer((_) async => true);
    when(() => storageRepo.getFileForAsset(any())).thenAnswer((_) async => null);

    endpoint = 'https://immich.example/api';
    token = 'secret-jwt-token';
    httpClient = MockClient((request) async {
      if (request.method == 'GET' && request.url.path.endsWith('/original')) {
        return http.Response.bytes(utf8.encode('RAW_ORIGINAL_BYTES'), 200);
      }
      return http.Response('Not found', 404);
    });
  });

  tearDown(() async {
    await db.close();
    if (await rootDir.exists()) {
      await rootDir.delete(recursive: true);
    }
  });

  ImagoEditorService createService() => ImagoEditorService(
    editorApi: editorApi,
    recipeRepo: recipeRepo,
    uploadRepo: uploadRepo,
    storageRepo: storageRepo,
    remoteAssetRepo: remoteAssetRepo,
    assetService: assetService,
    backgroundSync: backgroundSync,
    getTempDir: () async => tempDir,
    getSupportDir: () async => supportDir,
    httpClientFactory: () => httpClient,
    serverEndpointProvider: () => endpoint,
    accessTokenProvider: () => token,
    userIdProvider: () => 'user-1',
    deviceIdProvider: () => 'device-1',
  );

  Future<void> seedUser() async {
    await db.into(db.userEntity).insert(
      UserEntityCompanion.insert(id: 'user-1', name: 'Test User', email: 'test@example.com'),
    );
  }

  Future<void> seedRemoteAsset({required String id, String? stackId, String name = 'photo.dng'}) async {
    await db.into(db.remoteAssetEntity).insert(
      RemoteAssetEntityCompanion.insert(
        id: id,
        checksum: 'checksum-$id',
        ownerId: 'user-1',
        visibility: AssetVisibility.timeline,
        name: name,
        type: AssetType.image,
        stackId: Value(stackId),
      ),
    );
  }

  group('ImagoEditorService helpers', () {
    test('computeFileSha1Base64 matches expected SHA-1 digest', () async {
      final f = File(p.join(rootDir.path, 'sample.bin'));
      await f.writeAsBytes([1, 2, 3, 4, 5]);
      final expected = base64Encode(sha1.convert([1, 2, 3, 4, 5]).bytes);

      expect(await ImagoEditorService.computeFileSha1Base64(f), expected);
    });

    test('evictOriginalCacheIfNeeded removes oldest files above limit and skips .part files', () async {
      final cacheDir = await Directory(p.join(rootDir.path, 'cache')).create(recursive: true);
      final oldFile = File(p.join(cacheDir.path, 'old.jpg'))..writeAsBytesSync(List.filled(60, 1));
      await oldFile.setLastModified(DateTime.utc(2025, 1, 1));
      final midFile = File(p.join(cacheDir.path, 'mid.jpg'))..writeAsBytesSync(List.filled(60, 2));
      await midFile.setLastModified(DateTime.utc(2025, 1, 2));
      final newFile = File(p.join(cacheDir.path, 'new.jpg'))..writeAsBytesSync(List.filled(60, 3));
      await newFile.setLastModified(DateTime.utc(2025, 1, 3));
      final partFile = File(p.join(cacheDir.path, 'inflight.jpg.part'))..writeAsBytesSync(List.filled(100, 4));
      await partFile.setLastModified(DateTime.utc(2024, 1, 1));

      await ImagoEditorService.evictOriginalCacheIfNeeded(cacheDir, maxBytes: 120);

      expect(await oldFile.exists(), isFalse);
      expect(await midFile.exists(), isTrue);
      expect(await newFile.exists(), isTrue);
      expect(await partFile.exists(), isTrue);
    });

    test('resolveStackAssetIds handles unstacked, primary, and non-primary stack cases', () async {
      await seedUser();
      await seedRemoteAsset(id: 'orig-unstacked');
      await seedRemoteAsset(id: 'orig-primary', stackId: 'stack-b');
      await seedRemoteAsset(id: 'orig-child', stackId: 'stack-c');
      await seedRemoteAsset(id: 'other-primary', stackId: 'stack-c');

      await db.into(db.stackEntity).insert(
        StackEntityCompanion.insert(id: 'stack-b', ownerId: 'user-1', primaryAssetId: 'orig-primary'),
      );
      await db.into(db.stackEntity).insert(
        StackEntityCompanion.insert(id: 'stack-c', ownerId: 'user-1', primaryAssetId: 'other-primary'),
      );

      final service = createService();
      expect(await service.resolveStackAssetIds('orig-unstacked', 'new-a'), ['new-a', 'orig-unstacked']);
      expect(await service.resolveStackAssetIds('orig-primary', 'new-b'), ['new-b', 'orig-primary']);
      expect(await service.resolveStackAssetIds('orig-child', 'new-c'), ['new-c', 'other-primary', 'orig-child']);
    });
  });

  group('ImagoEditorService workflows', () {
    test('downloads original, uploads edited JPEG with checksum, stacks, and syncs recipe', () async {
      await seedUser();
      await seedRemoteAsset(id: 'remote-1');
      final remoteAsset = RemoteAssetFactory.create(id: 'remote-1', ownerId: 'user-1', name: 'sunset.dng');

      final exportFile = File(p.join(tempDir.path, 'export_sunset.jpg'));
      final jpegBytes = utf8.encode('EXPORTED_JPEG_DATA');
      await exportFile.writeAsBytes(jpegBytes);
      final expectedChecksum = base64Encode(sha1.convert(jpegBytes).bytes);

      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(
          status: 'exported',
          exportedJpegPath: exportFile.path,
          exportedFileName: 'sunset_imago.jpg',
          recipeJson: '{"exposure":0.7}',
          lookFingerprint: 'fp_0123456789abcdef',
          recipeCleared: false,
        ),
      );
      when(
        () => uploadRepo.uploadFile(
          file: any(named: 'file'),
          originalFileName: any(named: 'originalFileName'),
          fields: any(named: 'fields'),
          headers: any(named: 'headers'),
          cancelToken: any(named: 'cancelToken'),
          logContext: any(named: 'logContext'),
        ),
      ).thenAnswer((_) async => UploadResult.success(remoteAssetId: 'remote-edit-1'));

      final outcome = await createService().editAsset(asset: remoteAsset, darkMode: true);

      expect(outcome.status, ImagoEditOutcomeStatus.exportedAndStacked);
      expect(outcome.uploadedRemoteId, 'remote-edit-1');

      final request = verify(() => editorApi.openEditor(captureAny())).captured.single as ImagoEditRequest;
      expect(request.assetId, 'remote-1');
      expect(request.darkMode, isTrue);
      expect(request.canUploadToImmich, isTrue);
      expect(await File(request.originalFilePath).readAsString(), 'RAW_ORIGINAL_BYTES');

      final capturedHeaders =
          verify(
            () => uploadRepo.uploadFile(
              file: any(named: 'file'),
              originalFileName: 'sunset_imago.jpg',
              fields: any(named: 'fields'),
              headers: captureAny(named: 'headers'),
              cancelToken: any(named: 'cancelToken'),
              logContext: any(named: 'logContext'),
            ),
          ).captured.single
          as Map<String, String>?;
      expect(capturedHeaders, {'x-immich-checksum': expectedChecksum});

      verify(() => assetService.stack('user-1', ['remote-edit-1', 'remote-1'])).called(1);
      verify(() => backgroundSync.syncRemote(enqueue: true)).called(1);

      final saved = await recipeRepo.getByAssetId('remote-1');
      expect(saved?.derivedAssetId, 'remote-edit-1');
      expect(saved?.exportedLook, 'fp_0123456789abcdef');
      expect(await exportFile.exists(), isFalse);
      final pendingRoot = Directory(p.join(supportDir.path, 'imago_pending_uploads'));
      expect(await pendingRoot.list().toList(), isEmpty);
    });

    test('reopening a derived asset targets its original asset and initial recipe', () async {
      await seedUser();
      await seedRemoteAsset(id: 'orig-1', name: 'orig.dng');
      await seedRemoteAsset(id: 'derived-1', name: 'orig_imago.jpg');
      await recipeRepo.upsert(
        ImagoRecipeRecord(
          assetId: 'orig-1',
          recipeJson: '{"contrast":0.4}',
          lookFingerprint: 'fp-old',
          exportedLook: 'fp-old',
          derivedAssetId: 'derived-1',
          updatedAt: DateTime.utc(2026, 6, 10),
          pendingSync: false,
        ),
      );

      final derivedAsset = RemoteAssetFactory.create(id: 'derived-1', ownerId: 'user-1', name: 'orig_imago.jpg');
      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(status: 'cancelled', recipeCleared: false),
      );

      final outcome = await createService().editAsset(asset: derivedAsset, darkMode: false);
      expect(outcome.status, ImagoEditOutcomeStatus.cancelled);

      final req = verify(() => editorApi.openEditor(captureAny())).captured.single as ImagoEditRequest;
      expect(req.assetId, 'orig-1');
      expect(req.initialRecipeJson, '{"contrast":0.4}');
      expect(p.extension(req.originalFilePath), '.dng');
    });

    test('skips upload when exported look matches previously uploaded look', () async {
      await recipeRepo.upsert(
        ImagoRecipeRecord(
          assetId: 'remote-dup',
          recipeJson: '{"exposure":0.2}',
          lookFingerprint: 'fp-same',
          exportedLook: 'fp-same',
          derivedAssetId: 'derived-existing',
          updatedAt: DateTime.utc(2026, 6, 10),
          pendingSync: false,
        ),
      );
      final asset = RemoteAssetFactory.create(id: 'remote-dup', ownerId: 'user-1');
      final dupExport = File(p.join(tempDir.path, 'dup.jpg'))..writeAsBytesSync([9, 8, 7]);

      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(
          status: 'exported',
          exportedJpegPath: dupExport.path,
          recipeJson: '{"exposure":0.2}',
          lookFingerprint: 'fp-same',
          recipeCleared: false,
        ),
      );

      final outcome = await createService().editAsset(asset: asset, darkMode: false);
      expect(outcome.status, ImagoEditOutcomeStatus.duplicateSkipped);
      expect(outcome.uploadedRemoteId, 'derived-existing');
      verifyNever(
        () => uploadRepo.uploadFile(
          file: any(named: 'file'),
          originalFileName: any(named: 'originalFileName'),
          fields: any(named: 'fields'),
          headers: any(named: 'headers'),
          cancelToken: any(named: 'cancelToken'),
          logContext: any(named: 'logContext'),
        ),
      );
      expect(await dupExport.exists(), isFalse);
    });

    test('queues failed upload offline and completes on retryPendingUploads', () async {
      await seedUser();
      await seedRemoteAsset(id: 'remote-offline');
      final asset = RemoteAssetFactory.create(id: 'remote-offline', ownerId: 'user-1');
      final exportFile = File(p.join(tempDir.path, 'offline.jpg'))..writeAsBytesSync([5, 4, 3]);

      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(
          status: 'exported',
          exportedJpegPath: exportFile.path,
          recipeJson: '{"vibrance":0.3}',
          lookFingerprint: 'fp-offline-1234',
          recipeCleared: false,
        ),
      );
      when(
        () => uploadRepo.uploadFile(
          file: any(named: 'file'),
          originalFileName: any(named: 'originalFileName'),
          fields: any(named: 'fields'),
          headers: any(named: 'headers'),
          cancelToken: any(named: 'cancelToken'),
          logContext: any(named: 'logContext'),
        ),
      ).thenAnswer((_) async => UploadResult.error(errorMessage: 'Network unreachable', statusCode: 503));

      final service = createService();
      final firstOutcome = await service.editAsset(asset: asset, darkMode: false);
      expect(firstOutcome.status, ImagoEditOutcomeStatus.queuedOffline);

      final pendingRoot = Directory(p.join(supportDir.path, 'imago_pending_uploads'));
      expect(await pendingRoot.list().toList(), hasLength(1));

      when(
        () => uploadRepo.uploadFile(
          file: any(named: 'file'),
          originalFileName: any(named: 'originalFileName'),
          fields: any(named: 'fields'),
          headers: any(named: 'headers'),
          cancelToken: any(named: 'cancelToken'),
          logContext: any(named: 'logContext'),
        ),
      ).thenAnswer((_) async => UploadResult.success(remoteAssetId: 'remote-retried-1'));

      await service.retryPendingUploads();

      verify(() => assetService.stack('user-1', ['remote-retried-1', 'remote-offline'])).called(1);
      final updated = await recipeRepo.getByAssetId('remote-offline');
      expect(updated?.derivedAssetId, 'remote-retried-1');
      expect(await pendingRoot.list().toList(), isEmpty);
    });

    test('saves and clears recipe without export upload', () async {
      final asset = RemoteAssetFactory.create(id: 'remote-save', ownerId: 'user-1');
      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(
          status: 'recipe_saved',
          recipeJson: '{"saturation":-0.1}',
          lookFingerprint: 'fp-save-1',
          recipeCleared: false,
        ),
      );

      final service = createService();
      final savedOutcome = await service.editAsset(asset: asset, darkMode: false);
      expect(savedOutcome.status, ImagoEditOutcomeStatus.recipeSaved);
      expect((await recipeRepo.getByAssetId('remote-save'))?.recipeJson, '{"saturation":-0.1}');

      when(() => editorApi.openEditor(any())).thenAnswer(
        (_) async => ImagoEditResponse(status: 'recipe_saved', recipeCleared: true),
      );
      final clearedOutcome = await service.editAsset(asset: asset, darkMode: false);
      expect(clearedOutcome.status, ImagoEditOutcomeStatus.recipeCleared);
      expect(await recipeRepo.getByAssetId('remote-save'), isNull);
      verify(() => assetsApi.deleteAssetMetadata('remote-save', kImagoRecipeMetadataKey)).called(1);
    });
  });
}
