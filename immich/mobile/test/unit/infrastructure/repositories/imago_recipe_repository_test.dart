import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/infrastructure/repositories/imago_recipe.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/sync_stream.repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/api.dart';

class _MockAssetsApi extends Mock implements AssetsApi {}

void main() {
  late Drift db;
  late _MockAssetsApi assetsApi;
  late ImagoRecipeRepository repo;
  late SyncStreamRepository syncRepo;

  setUpAll(() {
    registerFallbackValue(AssetMetadataUpsertDto(items: const []));
  });

  setUp(() {
    db = Drift(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    assetsApi = _MockAssetsApi();
    repo = ImagoRecipeRepository(db, assetsApi: assetsApi);
    syncRepo = SyncStreamRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  ImagoRecipeRecord makeRecord({
    String assetId = 'asset-1',
    String recipeJson = '{"exposure":0.35}',
    String lookFingerprint = 'look-hash-1',
    String? exportedLook,
    String? derivedAssetId,
    bool pendingSync = true,
  }) => ImagoRecipeRecord(
    assetId: assetId,
    recipeJson: recipeJson,
    lookFingerprint: lookFingerprint,
    exportedLook: exportedLook,
    derivedAssetId: derivedAssetId,
    updatedAt: DateTime.utc(2026, 6, 10, 12, 0),
    pendingSync: pendingSync,
  );

  group('ImagoRecipeRepository CRUD & Sync', () {
    test('upserts, reads by assetId & derivedAssetId, marks synced, and deletes', () async {
      final record = makeRecord(
        exportedLook: 'look-hash-1',
        derivedAssetId: 'derived-1',
        pendingSync: true,
      );
      await repo.upsert(record);

      final loaded = await repo.getByAssetId('asset-1');
      expect(loaded, isNotNull);
      expect(loaded!.recipeJson, '{"exposure":0.35}');
      expect(loaded.lookFingerprint, 'look-hash-1');
      expect(loaded.exportedLook, 'look-hash-1');
      expect(loaded.derivedAssetId, 'derived-1');
      expect(loaded.pendingSync, isTrue);

      final byDerived = await repo.getByDerivedAssetId('derived-1');
      expect(byDerived?.assetId, 'asset-1');

      final pending = await repo.getPendingSync();
      expect(pending.map((e) => e.assetId), ['asset-1']);

      await repo.markSynced('asset-1');
      final synced = await repo.getByAssetId('asset-1');
      expect(synced?.pendingSync, isFalse);
      expect(await repo.getPendingSync(), isEmpty);

      await repo.deleteByAssetId('asset-1');
      expect(await repo.getByAssetId('asset-1'), isNull);
    });

    test('syncRecipeToServer uploads imago-recipe metadata and clears pendingSync', () async {
      final record = makeRecord(pendingSync: true);
      await repo.upsert(record);
      when(() => assetsApi.updateAssetMetadata('asset-1', any())).thenAnswer((_) async => const []);

      final ok = await repo.syncRecipeToServer('asset-1', record);
      expect(ok, isTrue);

      final captured =
          verify(() => assetsApi.updateAssetMetadata('asset-1', captureAny())).captured.single
              as AssetMetadataUpsertDto;
      expect(captured.items, hasLength(1));
      expect(captured.items.first.key, kImagoRecipeMetadataKey);
      expect(captured.items.first.value['lookFingerprint'], 'look-hash-1');
      expect(captured.items.first.value['recipe'], {'exposure': 0.35});

      final stored = await repo.getByAssetId('asset-1');
      expect(stored?.pendingSync, isFalse);
    });

    test('syncRecipeToServer skips payloads exceeding 512 KB and keeps pendingSync', () async {
      final hugeNote = 'x' * (kImagoRecipeMaxBytes + 2048);
      final record = makeRecord(
        recipeJson: jsonEncode({'note': hugeNote}),
        pendingSync: true,
      );
      await repo.upsert(record);

      final ok = await repo.syncRecipeToServer('asset-1', record);
      expect(ok, isFalse);
      verifyNever(() => assetsApi.updateAssetMetadata(any(), any()));

      final stored = await repo.getByAssetId('asset-1');
      expect(stored?.pendingSync, isTrue);
    });

    test('syncRecipeToServer handles API errors gracefully and keeps pendingSync', () async {
      final record = makeRecord(pendingSync: true);
      await repo.upsert(record);
      when(() => assetsApi.updateAssetMetadata(any(), any())).thenThrow(Exception('network error'));

      final ok = await repo.syncRecipeToServer('asset-1', record);
      expect(ok, isFalse);

      final stored = await repo.getByAssetId('asset-1');
      expect(stored?.pendingSync, isTrue);
    });

    test('deleteRecipeFromServer removes imago-recipe key on server', () async {
      when(() => assetsApi.deleteAssetMetadata('asset-1', kImagoRecipeMetadataKey)).thenAnswer((_) async {});

      final ok = await repo.deleteRecipeFromServer('asset-1');
      expect(ok, isTrue);
      verify(() => assetsApi.deleteAssetMetadata('asset-1', kImagoRecipeMetadataKey)).called(1);
    });
  });

  group('SyncStreamRepository IMAGO metadata integration', () {
    test('updateAssetsMetadataV1 persists imago-recipe entries and ignores other keys', () async {
      await syncRepo.updateAssetsMetadataV1([
        SyncAssetMetadataV1(
          assetId: 'remote-1',
          key: 'other-plugin-key',
          value: {'foo': 'bar'},
        ),
        SyncAssetMetadataV1(
          assetId: 'remote-1',
          key: kImagoRecipeMetadataKey,
          value: {
            'recipe': {'contrast': 0.25},
            'lookFingerprint': 'fp-sync-1',
            'exportedLook': 'fp-sync-1',
            'derivedAssetId': 'remote-edit-1',
            'updatedAt': '2026-06-10T14:30:00.000Z',
          },
        ),
      ]);

      final record = await repo.getByAssetId('remote-1');
      expect(record, isNotNull);
      expect(jsonDecode(record!.recipeJson), {'contrast': 0.25});
      expect(record.lookFingerprint, 'fp-sync-1');
      expect(record.exportedLook, 'fp-sync-1');
      expect(record.derivedAssetId, 'remote-edit-1');
      expect(record.pendingSync, isFalse);
    });

    test('deleteAssetsMetadataV1 deletes imago-recipe row and ignores other keys', () async {
      await repo.upsert(makeRecord(assetId: 'remote-1', pendingSync: false));

      await syncRepo.deleteAssetsMetadataV1([
        SyncAssetMetadataDeleteV1(assetId: 'remote-1', key: 'unrelated-key'),
      ]);
      expect(await repo.getByAssetId('remote-1'), isNotNull);

      await syncRepo.deleteAssetsMetadataV1([
        SyncAssetMetadataDeleteV1(assetId: 'remote-1', key: kImagoRecipeMetadataKey),
      ]);
      expect(await repo.getByAssetId('remote-1'), isNull);
    });
  });
}
