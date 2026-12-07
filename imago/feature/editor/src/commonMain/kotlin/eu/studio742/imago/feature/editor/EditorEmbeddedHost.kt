package eu.studio742.imago.feature.editor

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import eu.studio742.imago.core.designsystem.EditorShareTarget
import eu.studio742.imago.core.designsystem.i18n.UiText
import eu.studio742.imago.core.model.EditRecipe
import java.io.File

/** Minimal photo preview descriptor used by the gallery recipe publisher picker slot. */
data class LibraryPhotoPreview(
    val previewUrl: String,
    val apiKey: String,
)

/**
 * Host callback for embedded integration (e.g. Immich Android).
 * When provided via [LocalEmbeddedExportHost], the Export dialog shows a host-managed
 * "Save & Stack in Immich" primary action instead of IMAGO's multi-server selector.
 */
class EmbeddedExportHost(
    val canUploadToImmich: Boolean,
    val onExport: suspend (
        asset: EditorAsset,
        jpeg: File,
        fileName: String,
        recipe: EditRecipe,
        lookFingerprint: String,
    ) -> UiText?,
)

val LocalEmbeddedExportHost = staticCompositionLocalOf<EmbeddedExportHost?> { null }
val LocalEditorViewModelFactory = staticCompositionLocalOf<(@Composable () -> EditorViewModel)?> { null }
val LocalRecipeLibraryViewModelFactory = staticCompositionLocalOf<(@Composable () -> RecipeLibraryViewModel)?> { null }
val LocalEditedShare = staticCompositionLocalOf<EditorShareTarget?> { null }
val LocalExportLibrarySelector = staticCompositionLocalOf<(@Composable (originId: String?, onSelected: (String?) -> Unit) -> Unit)?> { null }
val LocalLibraryPhotoPicker = staticCompositionLocalOf<(@Composable (title: String, onPicked: (LibraryPhotoPreview?) -> Unit, onCancel: () -> Unit) -> Unit)?> { null }
