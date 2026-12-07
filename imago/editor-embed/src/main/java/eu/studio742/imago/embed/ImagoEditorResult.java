package eu.studio742.imago.embed;

/**
 * Pure Java result contract returned from {@link ImagoEditorActivity}.
 */
public final class ImagoEditorResult {
    public static final String STATUS_EXPORTED = "exported";
    public static final String STATUS_RECIPE_SAVED = "recipe_saved";
    public static final String STATUS_CANCELLED = "cancelled";
    public static final String STATUS_ERROR = "error";

    public final String status;
    public final String exportedJpegPath;
    public final String exportedFileName;
    public final String recipeFilePath;
    public final String lookFingerprint;
    public final boolean recipeCleared;
    public final String errorMessage;

    public ImagoEditorResult(
            String status,
            String exportedJpegPath,
            String exportedFileName,
            String recipeFilePath,
            String lookFingerprint,
            boolean recipeCleared,
            String errorMessage
    ) {
        this.status = status;
        this.exportedJpegPath = exportedJpegPath;
        this.exportedFileName = exportedFileName;
        this.recipeFilePath = recipeFilePath;
        this.lookFingerprint = lookFingerprint;
        this.recipeCleared = recipeCleared;
        this.errorMessage = errorMessage;
    }
}
