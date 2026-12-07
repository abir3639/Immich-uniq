import 'package:drift/drift.dart';
import 'package:immich_mobile/data/db/util/datetime_clamp_type.dart';
import 'package:immich_mobile/data/db/util/defaults_mixin.dart';

@TableIndex.sql('CREATE INDEX IF NOT EXISTS idx_imago_recipe_derived_asset_id ON imago_recipe_entity (derived_asset_id)')
class ImagoRecipeEntity extends Table with DriftDefaultsMixin {
  const ImagoRecipeEntity();

  TextColumn get assetId => text()();

  TextColumn get recipeJson => text()();

  TextColumn get lookFingerprint => text()();

  TextColumn get exportedLook => text().nullable()();

  TextColumn get derivedAssetId => text().nullable()();

  DateTimeColumn get updatedAt => customType(clampedDateTime)();

  BoolColumn get pendingSync => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {assetId};
}
