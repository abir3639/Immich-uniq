import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/imago_editor_api.g.dart',
    kotlinOut: 'android/app/src/main/kotlin/app/alextran/immich/imago/ImagoEditor.g.kt',
    kotlinOptions: KotlinOptions(package: 'app.alextran.immich.imago'),
    dartOptions: DartOptions(),
    dartPackageName: 'immich_mobile',
  ),
)
class ImagoEditRequest {
  final String assetId;
  final String originalFilePath;
  final String fileName;
  final String checksum;
  final String fileCreatedAt;
  final String? initialRecipeJson;
  final bool darkMode;
  final bool canUploadToImmich;
  final int? originalWidth;
  final int? originalHeight;
  final String? exifOrientation;

  const ImagoEditRequest({
    required this.assetId,
    required this.originalFilePath,
    required this.fileName,
    required this.checksum,
    required this.fileCreatedAt,
    this.initialRecipeJson,
    required this.darkMode,
    required this.canUploadToImmich,
    this.originalWidth,
    this.originalHeight,
    this.exifOrientation,
  });
}

class ImagoEditResponse {
  final String status;
  final String? exportedJpegPath;
  final String? exportedFileName;
  final String? recipeJson;
  final String? lookFingerprint;
  final bool recipeCleared;
  final String? errorMessage;

  const ImagoEditResponse({
    required this.status,
    this.exportedJpegPath,
    this.exportedFileName,
    this.recipeJson,
    this.lookFingerprint,
    this.recipeCleared = false,
    this.errorMessage,
  });
}

@HostApi()
abstract class ImagoEditorHostApi {
  @async
  ImagoEditResponse openEditor(ImagoEditRequest request);
}
