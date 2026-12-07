package eu.studio742.imago.embed;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;

/**
 * Pure Java facade for launching IMAGO's native editor Activity from non-Kotlin-2.4 modules
 * (such as Flutter hosts on Kotlin 2.2.x) without Kotlin metadata compatibility issues.
 */
public final class ImagoEditorLauncher {
    static final String EXTRA_ASSET_ID = "eu.studio742.imago.embed.ASSET_ID";
    static final String EXTRA_ORIGINAL_FILE_PATH = "eu.studio742.imago.embed.ORIGINAL_FILE_PATH";
    static final String EXTRA_FILE_NAME = "eu.studio742.imago.embed.FILE_NAME";
    static final String EXTRA_CHECKSUM = "eu.studio742.imago.embed.CHECKSUM";
    static final String EXTRA_FILE_CREATED_AT = "eu.studio742.imago.embed.FILE_CREATED_AT";
    static final String EXTRA_INITIAL_RECIPE_FILE_PATH = "eu.studio742.imago.embed.INITIAL_RECIPE_FILE_PATH";
    static final String EXTRA_OUTPUT_DIR_PATH = "eu.studio742.imago.embed.OUTPUT_DIR_PATH";
    static final String EXTRA_DARK_MODE = "eu.studio742.imago.embed.DARK_MODE";
    static final String EXTRA_CAN_UPLOAD_TO_IMMICH = "eu.studio742.imago.embed.CAN_UPLOAD_TO_IMMICH";
    static final String EXTRA_ORIGINAL_WIDTH = "eu.studio742.imago.embed.ORIGINAL_WIDTH";
    static final String EXTRA_ORIGINAL_HEIGHT = "eu.studio742.imago.embed.ORIGINAL_HEIGHT";
    static final String EXTRA_EXIF_ORIENTATION = "eu.studio742.imago.embed.EXIF_ORIENTATION";

    static final String EXTRA_RESULT_STATUS = "eu.studio742.imago.embed.RESULT_STATUS";
    static final String EXTRA_RESULT_EXPORTED_JPEG_PATH = "eu.studio742.imago.embed.RESULT_EXPORTED_JPEG_PATH";
    static final String EXTRA_RESULT_EXPORTED_FILE_NAME = "eu.studio742.imago.embed.RESULT_EXPORTED_FILE_NAME";
    static final String EXTRA_RESULT_RECIPE_FILE_PATH = "eu.studio742.imago.embed.RESULT_RECIPE_FILE_PATH";
    static final String EXTRA_RESULT_LOOK_FINGERPRINT = "eu.studio742.imago.embed.RESULT_LOOK_FINGERPRINT";
    static final String EXTRA_RESULT_RECIPE_CLEARED = "eu.studio742.imago.embed.RESULT_RECIPE_CLEARED";
    static final String EXTRA_RESULT_ERROR_MESSAGE = "eu.studio742.imago.embed.RESULT_ERROR_MESSAGE";

    private ImagoEditorLauncher() {}

    public static Intent createIntent(Context context, ImagoEditorRequest request) {
        Intent intent = new Intent(context, ImagoEditorActivity.class);
        intent.putExtra(EXTRA_ASSET_ID, request.assetId);
        intent.putExtra(EXTRA_ORIGINAL_FILE_PATH, request.originalFilePath);
        intent.putExtra(EXTRA_FILE_NAME, request.fileName);
        intent.putExtra(EXTRA_CHECKSUM, request.checksum);
        intent.putExtra(EXTRA_FILE_CREATED_AT, request.fileCreatedAt);
        if (request.initialRecipeFilePath != null) {
            intent.putExtra(EXTRA_INITIAL_RECIPE_FILE_PATH, request.initialRecipeFilePath);
        }
        intent.putExtra(EXTRA_OUTPUT_DIR_PATH, request.outputDirPath);
        intent.putExtra(EXTRA_DARK_MODE, request.darkMode);
        intent.putExtra(EXTRA_CAN_UPLOAD_TO_IMMICH, request.canUploadToImmich);
        if (request.originalWidth != null) {
            intent.putExtra(EXTRA_ORIGINAL_WIDTH, request.originalWidth.intValue());
        }
        if (request.originalHeight != null) {
            intent.putExtra(EXTRA_ORIGINAL_HEIGHT, request.originalHeight.intValue());
        }
        if (request.exifOrientation != null) {
            intent.putExtra(EXTRA_EXIF_ORIENTATION, request.exifOrientation);
        }
        return intent;
    }

    static ImagoEditorRequest readRequest(Intent intent) {
        if (intent == null) {
            return null;
        }
        String assetId = intent.getStringExtra(EXTRA_ASSET_ID);
        String originalFilePath = intent.getStringExtra(EXTRA_ORIGINAL_FILE_PATH);
        String fileName = intent.getStringExtra(EXTRA_FILE_NAME);
        String outputDirPath = intent.getStringExtra(EXTRA_OUTPUT_DIR_PATH);
        if (assetId == null || originalFilePath == null || fileName == null || outputDirPath == null) {
            return null;
        }
        String checksum = intent.getStringExtra(EXTRA_CHECKSUM);
        String fileCreatedAt = intent.getStringExtra(EXTRA_FILE_CREATED_AT);
        Integer originalWidth = intent.hasExtra(EXTRA_ORIGINAL_WIDTH)
                ? intent.getIntExtra(EXTRA_ORIGINAL_WIDTH, 0)
                : null;
        Integer originalHeight = intent.hasExtra(EXTRA_ORIGINAL_HEIGHT)
                ? intent.getIntExtra(EXTRA_ORIGINAL_HEIGHT, 0)
                : null;
        return new ImagoEditorRequest(
                assetId,
                originalFilePath,
                fileName,
                checksum != null ? checksum : "",
                fileCreatedAt != null ? fileCreatedAt : "",
                intent.getStringExtra(EXTRA_INITIAL_RECIPE_FILE_PATH),
                outputDirPath,
                intent.getBooleanExtra(EXTRA_DARK_MODE, true),
                intent.getBooleanExtra(EXTRA_CAN_UPLOAD_TO_IMMICH, false),
                originalWidth,
                originalHeight,
                intent.getStringExtra(EXTRA_EXIF_ORIENTATION)
        );
    }

    static Intent createResultIntent(ImagoEditorResult result) {
        Intent data = new Intent();
        data.putExtra(EXTRA_RESULT_STATUS, result.status);
        if (result.exportedJpegPath != null) {
            data.putExtra(EXTRA_RESULT_EXPORTED_JPEG_PATH, result.exportedJpegPath);
        }
        if (result.exportedFileName != null) {
            data.putExtra(EXTRA_RESULT_EXPORTED_FILE_NAME, result.exportedFileName);
        }
        if (result.recipeFilePath != null) {
            data.putExtra(EXTRA_RESULT_RECIPE_FILE_PATH, result.recipeFilePath);
        }
        if (result.lookFingerprint != null) {
            data.putExtra(EXTRA_RESULT_LOOK_FINGERPRINT, result.lookFingerprint);
        }
        data.putExtra(EXTRA_RESULT_RECIPE_CLEARED, result.recipeCleared);
        if (result.errorMessage != null) {
            data.putExtra(EXTRA_RESULT_ERROR_MESSAGE, result.errorMessage);
        }
        return data;
    }

    public static ImagoEditorResult parseResult(int resultCode, Intent data) {
        if (data == null) {
            if (resultCode == Activity.RESULT_CANCELED) {
                return new ImagoEditorResult(
                        ImagoEditorResult.STATUS_CANCELLED,
                        null,
                        null,
                        null,
                        null,
                        false,
                        null
                );
            }
            return new ImagoEditorResult(
                    ImagoEditorResult.STATUS_ERROR,
                    null,
                    null,
                    null,
                    null,
                    false,
                    "Editor finished without result payload"
            );
        }
        String status = data.getStringExtra(EXTRA_RESULT_STATUS);
        if (status == null) {
            status = resultCode == Activity.RESULT_CANCELED
                    ? ImagoEditorResult.STATUS_CANCELLED
                    : ImagoEditorResult.STATUS_ERROR;
        }
        return new ImagoEditorResult(
                status,
                data.getStringExtra(EXTRA_RESULT_EXPORTED_JPEG_PATH),
                data.getStringExtra(EXTRA_RESULT_EXPORTED_FILE_NAME),
                data.getStringExtra(EXTRA_RESULT_RECIPE_FILE_PATH),
                data.getStringExtra(EXTRA_RESULT_LOOK_FINGERPRINT),
                data.getBooleanExtra(EXTRA_RESULT_RECIPE_CLEARED, false),
                data.getStringExtra(EXTRA_RESULT_ERROR_MESSAGE)
        );
    }
}
