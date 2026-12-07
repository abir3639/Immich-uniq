package eu.studio742.imago.feature.editor

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import eu.studio742.imago.core.designsystem.EditorShareTarget
import eu.studio742.imago.core.designsystem.i18n.UiText
import eu.studio742.imago.core.designsystem.i18n.uiText
import eu.studio742.imago.core.model.EditRecipe
import eu.studio742.imago.feature.editor.resources.*
import java.io.File
import org.jetbrains.compose.resources.StringResource

/** The export on Android: the original at full resolution through BitmapFactory, and the gallery. */
class AndroidEditorExporter(
    private val fullResolution: FullResolutionExporter,
    private val gallery: GalleryExporter,
) : EditorExporter {
    override suspend fun renderJpeg(asset: EditorAsset, recipe: EditRecipe, onPhase: (UiText) -> Unit): File =
        fullResolution.renderJpeg(asset, recipe, onPhase)

    override suspend fun saveToDevice(jpeg: File, fileName: String, createdAt: String): UiText {
        gallery.saveJpeg(jpeg, fileName, createdAt)
        return uiText(Res.string.editor_saved_to_gallery)
    }

    override suspend fun saveOriginalToDevice(file: File, fileName: String, isVideo: Boolean, createdAt: String): UiText {
        gallery.saveOriginal(file, fileName, isVideo, createdAt)
        return uiText(Res.string.editor_original_saved_to_gallery)
    }
}

@Composable
actual fun editorViewModel(): EditorViewModel {
    val factory = LocalEditorViewModelFactory.current
        ?: error("Provide LocalEditorViewModelFactory or pass an explicit EditorViewModel.")
    return factory()
}

@Composable
actual fun recipeLibraryViewModel(): RecipeLibraryViewModel {
    val factory = LocalRecipeLibraryViewModelFactory.current
        ?: error("Provide LocalRecipeLibraryViewModelFactory or pass an explicit RecipeLibraryViewModel.")
    return factory()
}

@Composable
actual fun rememberSaveToDevice(onSave: () -> Unit, onDenied: () -> Unit): () -> Unit {
    val context = LocalContext.current
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) onSave() else onDenied()
    }
    return {
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            permission.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        } else {
            onSave()
        }
    }
}

actual val SaveToDeviceLabel: StringResource get() = Res.string.editor_save_to_gallery

@Composable
actual fun rememberEditedShare(): EditorShareTarget? = LocalEditedShare.current

actual fun Modifier.excludeSystemGestures(): Modifier = systemGestureExclusion()
