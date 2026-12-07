package eu.studio742.imago.embed;

/**
 * Pure Java launch request contract for embedding IMAGO in host Android apps.
 * Large JSON payloads are always transferred via app-private files to avoid Binder limits.
 */
public final class ImagoEditorRequest {
    public final String assetId;
    public final String originalFilePath;
    public final String fileName;
    public final String checksum;
    public final String fileCreatedAt;
    public final String initialRecipeFilePath;
    public final String outputDirPath;
    public final boolean darkMode;
    public final boolean canUploadToImmich;
    public final Integer originalWidth;
    public final Integer originalHeight;
    public final String exifOrientation;

    public ImagoEditorRequest(
            String assetId,
            String originalFilePath,
            String fileName,
            String checksum,
            String fileCreatedAt,
            String initialRecipeFilePath,
            String outputDirPath,
            boolean darkMode,
            boolean canUploadToImmich,
            Integer originalWidth,
            Integer originalHeight,
            String exifOrientation
    ) {
        this.assetId = assetId;
        this.originalFilePath = originalFilePath;
        this.fileName = fileName;
        this.checksum = checksum;
        this.fileCreatedAt = fileCreatedAt;
        this.initialRecipeFilePath = initialRecipeFilePath;
        this.outputDirPath = outputDirPath;
        this.darkMode = darkMode;
        this.canUploadToImmich = canUploadToImmich;
        this.originalWidth = originalWidth;
        this.originalHeight = originalHeight;
        this.exifOrientation = exifOrientation;
    }
}
