import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:immich_mobile/data/db/main/database.dart';
import 'package:immich_mobile/data/db/main/table/asset/imago_recipe.drift.dart';
import 'package:logging/logging.dart';
import 'package:openapi/api.dart';

const kImagoRecipeMetadataKey = 'imago-recipe';
const kImagoRecipeMaxBytes = 512 * 1024;

class ImagoRecipeRecord {
  final String assetId;
  final String recipeJson;
  final String lookFingerprint;
  final String? exportedLook;
  final String? derivedAssetId;
  final DateTime updatedAt;
  final bool pendingSync;

  const ImagoRecipeRecord({
    required this.assetId,
    required this.recipeJson,
    required this.lookFingerprint,
    this.exportedLook,
    this.derivedAssetId,
    required this.updatedAt,
    this.pendingSync = false,
  });

  ImagoRecipeRecord copyWith({
    String? assetId,
    String? recipeJson,
    String? lookFingerprint,
    String? exportedLook,
    bool clearExportedLook = false,
    String? derivedAssetId,
    bool clearDerivedAssetId = false,
    DateTime? updatedAt,
    bool? pendingSync,
  }) {
    return ImagoRecipeRecord(
      assetId: assetId ?? this.assetId,
      recipeJson: recipeJson ?? this.recipeJson,
      lookFingerprint: lookFingerprint ?? this.lookFingerprint,
      exportedLook: clearExportedLook ? null : (exportedLook ?? this.exportedLook),
      derivedAssetId: clearDerivedAssetId ? null : (derivedAssetId ?? this.derivedAssetId),
      updatedAt: updatedAt ?? this.updatedAt,
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }
}

class ImagoRecipeRepository {
  final Drift _db;
  final AssetsApi? _assetsApi;
  final Logger _logger = Logger('ImagoRecipeRepository');

  ImagoRecipeRepository(this._db, {AssetsApi? assetsApi}) : _assetsApi = assetsApi;

  Future<ImagoRecipeRecord?> getByAssetId(String assetId) async {
    final row = await (_db.select(_db.imagoRecipeEntity)..where((t) => t.assetId.equals(assetId))).getSingleOrNull();
    return row?.toRecord();
  }

  Future<ImagoRecipeRecord?> getByDerivedAssetId(String derivedAssetId) async {
    final query = _db.select(_db.imagoRecipeEntity)
      ..where((t) => t.derivedAssetId.equals(derivedAssetId))
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row?.toRecord();
  }

  Future<List<ImagoRecipeRecord>> getPendingSync() async {
    final rows = await (_db.select(_db.imagoRecipeEntity)..where((t) => t.pendingSync.equals(true))).get();
    return rows.map((row) => row.toRecord()).toList();
  }

  Future<void> upsert(ImagoRecipeRecord record) async {
    final companion = ImagoRecipeEntityCompanion(
      assetId: Value(record.assetId),
      recipeJson: Value(record.recipeJson),
      lookFingerprint: Value(record.lookFingerprint),
      exportedLook: Value(record.exportedLook),
      derivedAssetId: Value(record.derivedAssetId),
      updatedAt: Value(record.updatedAt.toUtc()),
      pendingSync: Value(record.pendingSync),
    );
    await _db
        .into(_db.imagoRecipeEntity)
        .insert(
          companion,
          onConflict: DoUpdate((_) => companion),
        );
  }

  Future<void> deleteByAssetId(String assetId) async {
    await (_db.delete(_db.imagoRecipeEntity)..where((t) => t.assetId.equals(assetId))).go();
  }

  Future<void> markSynced(String assetId) async {
    await (_db.update(_db.imagoRecipeEntity)..where((t) => t.assetId.equals(assetId))).write(
      const ImagoRecipeEntityCompanion(pendingSync: Value(false)),
    );
  }

  Map<String, Object?> buildMetadataPayload(ImagoRecipeRecord record) {
    final decodedRecipe = jsonDecode(record.recipeJson);
    return <String, Object?>{
      'recipe': decodedRecipe,
      'lookFingerprint': record.lookFingerprint,
      if (record.exportedLook != null) 'exportedLook': record.exportedLook,
      if (record.derivedAssetId != null) 'derivedAssetId': record.derivedAssetId,
      'updatedAt': record.updatedAt.toUtc().toIso8601String(),
    };
  }

  Future<bool> syncRecipeToServer(String remoteAssetId, ImagoRecipeRecord record) async {
    final api = _assetsApi;
    if (api == null) {
      return false;
    }
    try {
      final payload = buildMetadataPayload(record);
      final byteLength = utf8.encode(jsonEncode(payload)).length;
      if (byteLength > kImagoRecipeMaxBytes) {
        _logger.warning(
          'Skipping server metadata sync for $remoteAssetId: recipe payload ($byteLength bytes) exceeds $kImagoRecipeMaxBytes bytes',
        );
        return false;
      }
      await api.updateAssetMetadata(
        remoteAssetId,
        AssetMetadataUpsertDto(
          items: [
            AssetMetadataUpsertItemDto(key: kImagoRecipeMetadataKey, value: payload),
          ],
        ),
      );
      await markSynced(record.assetId);
      return true;
    } catch (error) {
      _logger.warning('Failed to sync IMAGO recipe metadata for $remoteAssetId: ${error.runtimeType}');
      return false;
    }
  }

  Future<bool> deleteRecipeFromServer(String remoteAssetId) async {
    final api = _assetsApi;
    if (api == null) {
      return false;
    }
    try {
      await api.deleteAssetMetadata(remoteAssetId, kImagoRecipeMetadataKey);
      return true;
    } catch (error) {
      _logger.warning('Failed to delete IMAGO recipe metadata for $remoteAssetId: ${error.runtimeType}');
      return false;
    }
  }
}

extension on ImagoRecipeEntityData {
  ImagoRecipeRecord toRecord() => ImagoRecipeRecord(
    assetId: assetId,
    recipeJson: recipeJson,
    lookFingerprint: lookFingerprint,
    exportedLook: exportedLook,
    derivedAssetId: derivedAssetId,
    updatedAt: updatedAt,
    pendingSync: pendingSync,
  );
}
