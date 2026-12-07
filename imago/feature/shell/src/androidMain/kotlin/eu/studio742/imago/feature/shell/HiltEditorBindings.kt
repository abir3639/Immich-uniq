package eu.studio742.imago.feature.shell

import android.content.Context
import androidx.hilt.navigation.compose.hiltViewModel
import dagger.Binds
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import eu.studio742.imago.core.data.ConfigurationRepository
import eu.studio742.imago.core.data.DerivedAssetRepository
import eu.studio742.imago.core.data.LibraryRepository
import eu.studio742.imago.core.data.RecipeRepository
import eu.studio742.imago.core.data.SavedRecipeRepository
import eu.studio742.imago.core.immich.ImmichApi
import eu.studio742.imago.core.immich.toEditorGateway
import eu.studio742.imago.core.model.EditRecipe
import eu.studio742.imago.feature.editor.AndroidEditorExporter
import eu.studio742.imago.feature.editor.EditorAsset
import eu.studio742.imago.feature.editor.EditorExporter
import eu.studio742.imago.feature.editor.EditorViewModel
import eu.studio742.imago.feature.editor.FullResolutionExporter
import eu.studio742.imago.feature.editor.GalleryExporter
import eu.studio742.imago.feature.editor.GeneratedMaskTools
import eu.studio742.imago.feature.editor.RecipeLibraryViewModel
import eu.studio742.imago.feature.editor.RecipePhotoRotation
import eu.studio742.imago.feature.editor.renderJpegOnce
import eu.studio742.imago.feature.editor.saveEditedToDevice
import eu.studio742.imago.feature.library.AssetUiModel
import eu.studio742.imago.feature.library.DeviceCopies
import eu.studio742.imago.feature.library.PhotoRotation
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The library selection's "Save to gallery": the editor's export, one photo at a time. */
class ExporterDeviceCopies @Inject constructor(
    @ApplicationContext private val context: Context,
    private val library: LibraryRepository,
    private val exporter: EditorExporter,
) : DeviceCopies {
    override suspend fun saveOriginal(asset: AssetUiModel) {
        val file = withContext(Dispatchers.IO) { File.createTempFile("download-", ".asset", context.cacheDir) }
        try {
            library.downloadOriginal(asset.id, file)
            exporter.saveOriginalToDevice(file, asset.fileName, asset.isVideo, asset.fileCreatedAt)
        } finally {
            file.delete()
        }
    }

    override suspend fun saveEdited(asset: AssetUiModel, recipe: EditRecipe) {
        val target = EditorAsset(asset.id, asset.checksum, asset.fileName, asset.previewUrl, asset.apiKey, asset.fileCreatedAt)
        exporter.saveEditedToDevice(target, recipe) {}
    }

    override suspend fun renderEdited(asset: AssetUiModel, recipe: EditRecipe, destination: File) {
        val target = EditorAsset(asset.id, asset.checksum, asset.fileName, asset.previewUrl, asset.apiKey, asset.fileCreatedAt)
        val jpeg = exporter.renderJpegOnce(target, recipe) {}
        try {
            withContext(Dispatchers.IO) { jpeg.copyTo(destination, overwrite = true) }
        } finally {
            jpeg.delete()
        }
    }
}

class HiltPhotoRotation @Inject constructor(
    recipes: RecipeRepository,
    immichApi: ImmichApi,
    configuration: ConfigurationRepository,
) : PhotoRotation {
    private val delegate = RecipePhotoRotation(recipes, immichApi.toEditorGateway(), configuration)
    override suspend fun rotateClockwise(assetId: String, checksum: String): EditRecipe =
        delegate.rotateClockwise(assetId, checksum)
}

@Module
@InstallIn(SingletonComponent::class)
object EditorProviders {
    @Provides
    @Singleton
    fun fullResolutionExporter(
        @ApplicationContext context: Context,
        library: LibraryRepository,
    ): FullResolutionExporter = FullResolutionExporter(context, library)

    @Provides
    @Singleton
    fun galleryExporter(@ApplicationContext context: Context): GalleryExporter = GalleryExporter(context)

    @Provides
    @Singleton
    fun editorExporter(
        fullResolution: FullResolutionExporter,
        gallery: GalleryExporter,
    ): EditorExporter = AndroidEditorExporter(fullResolution, gallery)
}

@Module
@InstallIn(SingletonComponent::class)
abstract class EditorBindings {
    @Binds abstract fun photoRotation(implementation: HiltPhotoRotation): PhotoRotation
    @Binds abstract fun deviceCopies(implementation: ExporterDeviceCopies): DeviceCopies
}

@HiltViewModel
class HiltEditorViewModel @Inject constructor(
    @ApplicationContext context: Context,
    recipes: RecipeRepository,
    savedRecipes: SavedRecipeRepository,
    derivedAssets: DerivedAssetRepository,
    configuration: ConfigurationRepository,
    immichApi: ImmichApi,
    exporter: EditorExporter,
    library: LibraryRepository,
    generatedMaskTools: GeneratedMaskTools,
) : EditorViewModel(context, recipes, savedRecipes, derivedAssets, configuration, immichApi.toEditorGateway(), exporter, library, generatedMaskTools)

@HiltViewModel
class HiltRecipeLibraryViewModel @Inject constructor(
    savedRecipes: SavedRecipeRepository,
) : RecipeLibraryViewModel(savedRecipes)
