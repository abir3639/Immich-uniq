package eu.studio742.imago.embed

import android.content.ClipData
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import eu.studio742.imago.core.data.DerivedAssetRepository
import eu.studio742.imago.core.data.EditorConfiguration
import eu.studio742.imago.core.data.EditorImmichExportResult
import eu.studio742.imago.core.data.EditorImmichGateway
import eu.studio742.imago.core.data.EditorImmichUploadResult
import eu.studio742.imago.core.data.EditorOriginalSource
import eu.studio742.imago.core.data.RecipeRepository
import eu.studio742.imago.core.data.SavedRecipeRepository
import eu.studio742.imago.core.data.lookFingerprint
import eu.studio742.imago.core.designsystem.EditorShareTarget
import eu.studio742.imago.core.designsystem.i18n.UiText
import eu.studio742.imago.core.model.AssetExif
import eu.studio742.imago.core.model.AssetType
import eu.studio742.imago.core.model.BuiltInRecipeMark
import eu.studio742.imago.core.model.EditRecipe
import eu.studio742.imago.core.model.ImmichAsset
import eu.studio742.imago.core.model.ImmichAssetDetail
import eu.studio742.imago.core.model.ImmichConnection
import eu.studio742.imago.core.model.ImmichEdit
import eu.studio742.imago.core.model.LibrarySource
import eu.studio742.imago.core.model.RecipePart
import eu.studio742.imago.core.model.SavedRecipe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File

internal val EmbeddedRecipeJson = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
}

internal fun writeAtomically(target: File, content: ByteArray) {
    target.parentFile?.mkdirs()
    val tmp = File(target.parentFile, "${target.name}.tmp")
    tmp.writeBytes(content)
    if (!tmp.renameTo(target)) {
        tmp.copyTo(target, overwrite = true)
        tmp.delete()
    }
}

/**
 * File-backed [RecipeRepository] scoped to one embedded editing session.
 * Reads optional initial recipe JSON from [initialRecipeFile] and persists updates atomically
 * to [outputRecipeFile].
 */
internal class FileRecipeRepository(
    private val initialRecipeFile: File?,
    private val outputRecipeFile: File,
    private val json: Json = EmbeddedRecipeJson,
) : RecipeRepository {
    private val lock = Mutex()
    private val initialRecipe: EditRecipe? by lazy {
        val file = initialRecipeFile ?: return@lazy null
        if (!file.isFile) return@lazy null
        runCatching { json.decodeFromString(EditRecipe.serializer(), file.readText()) }.getOrNull()
    }

    val hasInitialRecipe: Boolean
        get() = initialRecipe != null

    val initialLookFingerprint: String?
        get() = initialRecipe?.lookFingerprint()

    @Volatile
    var lastSavedRecipe: EditRecipe? = null
        private set

    @Volatile
    var wasSavedInSession: Boolean = false
        private set

    override suspend fun get(assetId: String): EditRecipe? = withContext(Dispatchers.IO) {
        lock.withLock {
            lastSavedRecipe?.let { return@withLock it.copy(assetId = assetId) }
            initialRecipe?.copy(assetId = assetId)
        }
    }

    override suspend fun save(recipe: EditRecipe) = withContext(Dispatchers.IO) {
        lock.withLock {
            val encoded = json.encodeToString(EditRecipe.serializer(), recipe).toByteArray(Charsets.UTF_8)
            writeAtomically(outputRecipeFile, encoded)
            lastSavedRecipe = recipe
            wasSavedInSession = true
        }
    }
}

@Serializable
internal data class StoredSavedRecipe(
    val id: String,
    val name: String,
    val collection: String,
    val recipeJson: String,
    val createdAt: String,
    val updatedAt: String,
    val parts: Set<RecipePart>? = null,
    val isFavorite: Boolean = false,
)

/**
 * App-private JSON persistence for user-saved IMAGO presets and built-in preset marks, avoiding
 * Room schema dependencies inside Immich Android.
 */
internal class JsonSavedRecipeRepository(
    private val storeDir: File,
    private val json: Json = EmbeddedRecipeJson,
) : SavedRecipeRepository {
    private val lock = Mutex()
    private val savedFile get() = File(storeDir, "saved_recipes.json")
    private val marksFile get() = File(storeDir, "built_in_marks.json")

    override suspend fun list(): List<SavedRecipe> = withContext(Dispatchers.IO) {
        lock.withLock { readSavedLocked().mapNotNull { it.toModelOrNull() } }
    }

    override suspend fun save(recipe: SavedRecipe) = withContext(Dispatchers.IO) {
        lock.withLock {
            val current = readSavedLocked().filterNot { it.id == recipe.id }.toMutableList()
            current.add(
                StoredSavedRecipe(
                    id = recipe.id,
                    name = recipe.name,
                    collection = recipe.collection,
                    recipeJson = json.encodeToString(EditRecipe.serializer(), recipe.recipe),
                    createdAt = recipe.createdAt,
                    updatedAt = recipe.updatedAt,
                    parts = recipe.parts,
                    isFavorite = recipe.isFavorite,
                ),
            )
            writeAtomically(savedFile, json.encodeToString(current).toByteArray(Charsets.UTF_8))
        }
    }

    override suspend fun delete(id: String) = withContext(Dispatchers.IO) {
        lock.withLock {
            val updated = readSavedLocked().filterNot { it.id == id }
            writeAtomically(savedFile, json.encodeToString(updated).toByteArray(Charsets.UTF_8))
        }
    }

    override suspend fun builtInMarks(): List<BuiltInRecipeMark> = withContext(Dispatchers.IO) {
        lock.withLock { readMarksLocked() }
    }

    override suspend fun saveBuiltInMark(mark: BuiltInRecipeMark) = withContext(Dispatchers.IO) {
        lock.withLock {
            val updated = readMarksLocked().filterNot { it.id == mark.id } + mark
            writeAtomically(marksFile, json.encodeToString(updated).toByteArray(Charsets.UTF_8))
        }
    }

    private fun readSavedLocked(): List<StoredSavedRecipe> {
        if (!savedFile.isFile) return emptyList()
        return runCatching { json.decodeFromString<List<StoredSavedRecipe>>(savedFile.readText()) }
            .getOrDefault(emptyList())
    }

    private fun readMarksLocked(): List<BuiltInRecipeMark> {
        if (!marksFile.isFile) return emptyList()
        return runCatching { json.decodeFromString<List<BuiltInRecipeMark>>(marksFile.readText()) }
            .getOrDefault(emptyList())
    }

    private fun StoredSavedRecipe.toModelOrNull(): SavedRecipe? {
        val decodedRecipe = runCatching { json.decodeFromString(EditRecipe.serializer(), recipeJson) }
            .getOrNull() ?: return null
        return SavedRecipe(
            id = id,
            name = name,
            collection = collection,
            recipe = decodedRecipe,
            createdAt = createdAt,
            updatedAt = updatedAt,
            parts = parts,
            isFavorite = isFavorite,
        )
    }
}

/**
 * Serves the staged original file without ever mutating or deleting it.
 */
internal class LocalFileOriginalSource(
    private val originalFile: File,
    private val assetId: String,
    private val fileName: String,
    private val checksum: String,
    private val fileCreatedAt: String,
    private val width: Int?,
    private val height: Int?,
    private val orientation: String?,
) : EditorOriginalSource {
    override suspend fun downloadOriginal(assetId: String, destination: File) = withContext(Dispatchers.IO) {
        check(originalFile.isFile) { "Staged original file does not exist: ${originalFile.name}" }
        destination.parentFile?.mkdirs()
        originalFile.copyTo(destination, overwrite = true)
        Unit
    }

    override suspend fun assetDetail(assetId: String): ImmichAssetDetail = ImmichAssetDetail(
        asset = ImmichAsset(
            id = this.assetId,
            checksum = checksum,
            originalFileName = fileName,
            fileCreatedAt = fileCreatedAt,
            localDateTime = fileCreatedAt,
            width = width?.toLong(),
            height = height?.toLong(),
            isFavorite = false,
            isEdited = false,
            type = AssetType.IMAGE,
            externalLibraryId = null,
        ),
        exif = AssetExif(
            imageWidth = width,
            imageHeight = height,
            orientation = orientation,
        ),
    )
}

internal class SharedPrefsEditorConfiguration(context: Context) : EditorConfiguration {
    private val prefs = context.applicationContext.getSharedPreferences("imago_embed_prefs", Context.MODE_PRIVATE)
    private val mutableBackground = MutableStateFlow(prefs.getString(KEY_EDITOR_BACKGROUND, null))

    override val libraries: StateFlow<List<LibrarySource>> = MutableStateFlow(emptyList<LibrarySource>()).asStateFlow()

    override val editorBackground: StateFlow<String?> = mutableBackground.asStateFlow()

    override fun setEditorBackground(background: String) {
        prefs.edit().putString(KEY_EDITOR_BACKGROUND, background).apply()
        mutableBackground.value = background
    }

    override val reelStyle: String?
        get() = prefs.getString(KEY_REEL_STYLE, null)

    override fun setReelStyle(style: String) {
        prefs.edit().putString(KEY_REEL_STYLE, style).apply()
    }

    override val brushTool: String?
        get() = prefs.getString(KEY_BRUSH_TOOL, null)

    override fun setBrushTool(encoded: String) {
        prefs.edit().putString(KEY_BRUSH_TOOL, encoded).apply()
    }

    override val retouchTool: String?
        get() = prefs.getString(KEY_RETOUCH_TOOL, null)

    override fun setRetouchTool(encoded: String) {
        prefs.edit().putString(KEY_RETOUCH_TOOL, encoded).apply()
    }

    override var recipePartsChoice: String?
        get() = prefs.getString(KEY_RECIPE_PARTS_CHOICE, null)
        set(value) {
            if (value == null) prefs.edit().remove(KEY_RECIPE_PARTS_CHOICE).apply()
            else prefs.edit().putString(KEY_RECIPE_PARTS_CHOICE, value).apply()
        }

    override var lastExportLibraryId: String? = null

    override fun source(id: String): LibrarySource = LibrarySource(id = id, name = "Immich")

    private companion object {
        const val KEY_EDITOR_BACKGROUND = "editor_background"
        const val KEY_REEL_STYLE = "reel_style"
        const val KEY_BRUSH_TOOL = "brush_tool"
        const val KEY_RETOUCH_TOOL = "retouch_tool"
        const val KEY_RECIPE_PARTS_CHOICE = "recipe_parts_choice"
    }
}

internal object NoOpDerivedAssetRepository : DerivedAssetRepository {
    override suspend fun record(originalAssetId: String, derivedAssetId: String) = Unit
    override suspend fun derivedIds(): Set<String> = emptySet()
}

internal object EmbeddedImmichGateway : EditorImmichGateway {
    private fun unsupported(): Nothing = error("Embedded editor delegates Immich networking to host")
    override suspend fun requireUploadPermission(connection: ImmichConnection) = unsupported()
    override suspend fun uploadAsset(
        connection: ImmichConnection,
        file: File,
        fileName: String,
        mimeType: String,
        fileCreatedAt: String,
    ): EditorImmichUploadResult = unsupported()

    override suspend fun exportEditedAsset(
        connection: ImmichConnection,
        originalAssetId: String,
        jpeg: File,
        fileName: String,
        fileCreatedAt: String,
    ): EditorImmichExportResult = unsupported()

    override suspend fun getAssetDetail(connection: ImmichConnection, assetId: String): ImmichAssetDetail = unsupported()
    override suspend fun getAssetEdits(connection: ImmichConnection, assetId: String): List<ImmichEdit> = unsupported()
    override suspend fun replaceAssetEdits(connection: ImmichConnection, assetId: String, edits: List<ImmichEdit>) = unsupported()
}

internal class EmbeddedFileProviderShare(private val context: Context) : EditorShareTarget {
    override suspend fun prepare(): File = withContext(Dispatchers.IO) {
        File(context.cacheDir, "imago_share").apply {
            deleteRecursively()
            mkdirs()
        }
    }

    override fun deliver(files: List<File>, mimeType: String): UiText? {
        if (files.isEmpty()) return null
        val authority = "${context.packageName}.imago.fileprovider"
        val uris = files.map { FileProvider.getUriForFile(context, authority, it) }
        val intent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris.single())
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE)
                .putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
        }
        intent.type = mimeType
        intent.clipData = ClipData.newRawUri(null, uris.first()).apply {
            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
        }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(Intent.createChooser(intent, null))
        return null
    }
}
