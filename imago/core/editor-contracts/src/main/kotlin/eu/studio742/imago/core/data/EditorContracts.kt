package eu.studio742.imago.core.data

import eu.studio742.imago.core.model.ImmichAssetDetail
import eu.studio742.imago.core.model.ImmichConnection
import eu.studio742.imago.core.model.ImmichEdit
import eu.studio742.imago.core.model.LibrarySource
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Minimal configuration contract required by the photo editor.
 * Implemented by IMAGO's ConfigurationRepository and by lightweight embedded hosts.
 */
interface EditorConfiguration {
    val libraries: StateFlow<List<LibrarySource>>
    val editorBackground: StateFlow<String?> get() = NoEditorBackground
    fun setEditorBackground(background: String) = Unit

    val reelStyle: String? get() = null
    fun setReelStyle(style: String) = Unit

    val brushTool: String? get() = null
    fun setBrushTool(encoded: String) = Unit

    val retouchTool: String? get() = null
    fun setRetouchTool(encoded: String) = Unit

    var recipePartsChoice: String?
        get() = null
        set(_) = Unit

    var lastExportLibraryId: String?

    fun source(id: String): LibrarySource
}

private val NoEditorBackground: StateFlow<String?> = MutableStateFlow(null)

/**
 * Minimal asset source contract required by the photo editor to read full-resolution originals
 * and basic asset details.
 */
interface EditorOriginalSource {
    suspend fun downloadOriginal(assetId: String, destination: File)
    suspend fun assetDetail(assetId: String): ImmichAssetDetail
    suspend fun stackChanged(assetId: String) = Unit
}

/**
 * Minimal Immich network gateway required by the photo editor for upload, stacking,
 * and geometry edit mirroring.
 */
interface EditorImmichGateway {
    suspend fun requireUploadPermission(connection: ImmichConnection)

    suspend fun uploadAsset(
        connection: ImmichConnection,
        file: File,
        fileName: String,
        mimeType: String,
        fileCreatedAt: String,
    ): EditorImmichUploadResult

    suspend fun exportEditedAsset(
        connection: ImmichConnection,
        originalAssetId: String,
        jpeg: File,
        fileName: String,
        fileCreatedAt: String,
    ): EditorImmichExportResult

    suspend fun getAssetDetail(connection: ImmichConnection, assetId: String): ImmichAssetDetail
    suspend fun getAssetEdits(connection: ImmichConnection, assetId: String): List<ImmichEdit>
    suspend fun replaceAssetEdits(connection: ImmichConnection, assetId: String, edits: List<ImmichEdit>)
}

data class EditorImmichUploadResult(val assetId: String, val status: String)

data class EditorImmichExportResult(
    val assetId: String,
    val status: String,
    val stackedWithOriginal: Boolean,
    val stackingFailed: Boolean,
    val stackingFailure: EditorStackingFailure? = null,
)

enum class EditorStackingFailure {
    PERMISSION,
    REJECTED,
    SERVER,
    UNREACHABLE,
    OTHER,
}
