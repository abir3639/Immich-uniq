package eu.studio742.imago.embed

import android.app.Activity
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalConfiguration
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import coil3.PlatformContext
import eu.studio742.imago.core.data.lookFingerprint
import eu.studio742.imago.core.designsystem.ImagoDarkPalette
import eu.studio742.imago.core.designsystem.ImagoLightPalette
import eu.studio742.imago.core.designsystem.ImagoTheme
import eu.studio742.imago.core.designsystem.i18n.LanguagePreference
import eu.studio742.imago.core.designsystem.i18n.ProvideAppLanguage
import eu.studio742.imago.core.model.AssetReference
import eu.studio742.imago.core.model.OPENED_LIBRARY_ID
import eu.studio742.imago.core.render.changesTheImage
import eu.studio742.imago.feature.editor.AndroidEditorExporter
import eu.studio742.imago.feature.editor.EditorAsset
import eu.studio742.imago.feature.editor.EditorRoute
import eu.studio742.imago.feature.editor.EditorViewModel
import eu.studio742.imago.feature.editor.FullResolutionExporter
import eu.studio742.imago.feature.editor.GalleryExporter
import eu.studio742.imago.feature.editor.GeneratedMaskTools
import eu.studio742.imago.feature.editor.EmbeddedExportHost
import eu.studio742.imago.feature.editor.LocalEditedShare
import eu.studio742.imago.feature.editor.LocalEditorViewModelFactory
import eu.studio742.imago.feature.editor.LocalEmbeddedExportHost
import eu.studio742.imago.feature.editor.LocalRecipeLibraryViewModelFactory
import eu.studio742.imago.feature.editor.RecipeLibraryViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

/**
 * Full IMAGO Compose + OpenGL ES photo editor Activity embedded inside the host Android app.
 */
class ImagoEditorActivity : ComponentActivity() {
    private var editorViewModel: EditorViewModel? = null
    private var recipeLibraryViewModel: RecipeLibraryViewModel? = null
    private var recipeRepository: FileRecipeRepository? = null
    private var outputRecipeFile: File? = null
    private var resultDelivered = false

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        val request = ImagoEditorLauncher.readRequest(intent)
        if (request == null) {
            finishWithError("Missing editor request parameters")
            return
        }
        val originalFile = File(request.originalFilePath)
        if (!originalFile.isFile || !originalFile.canRead()) {
            finishWithError("Original image file is missing or unreadable")
            return
        }
        val outputDir = File(request.outputDirPath).apply { mkdirs() }
        val outRecipeFile = File(outputDir, "recipe_out.json")
        outputRecipeFile = outRecipeFile

        ImagoEmbedRuntime.ensureInitialized(applicationContext)

        val scopedAssetId = AssetReference(OPENED_LIBRARY_ID, request.assetId).encode()
        val fileRecipes = FileRecipeRepository(
            initialRecipeFile = request.initialRecipeFilePath?.takeIf { it.isNotBlank() }?.let(::File),
            outputRecipeFile = outRecipeFile,
        )
        recipeRepository = fileRecipes

        val savedRecipes = JsonSavedRecipeRepository(File(filesDir, "imago_embed"))
        val originalSource = LocalFileOriginalSource(
            originalFile = originalFile,
            assetId = scopedAssetId,
            fileName = request.fileName,
            checksum = request.checksum,
            fileCreatedAt = request.fileCreatedAt,
            width = request.originalWidth,
            height = request.originalHeight,
            orientation = request.exifOrientation,
        )
        val configuration = SharedPrefsEditorConfiguration(applicationContext)
        val exporter = AndroidEditorExporter(
            fullResolution = FullResolutionExporter(applicationContext, originalSource),
            gallery = GalleryExporter(applicationContext),
        )

        val editorVm = ViewModelProvider(
            this,
            object : ViewModelProvider.Factory {
                @Suppress("UNCHECKED_CAST")
                override fun <T : ViewModel> create(modelClass: Class<T>): T = EditorViewModel(
                    context = applicationContext as PlatformContext,
                    recipes = fileRecipes,
                    savedRecipes = savedRecipes,
                    derivedAssets = NoOpDerivedAssetRepository,
                    configuration = configuration,
                    immichApi = EmbeddedImmichGateway,
                    exporter = exporter,
                    library = originalSource,
                    generatedMaskTools = GeneratedMaskTools(null),
                ) as T
            },
        )[EditorViewModel::class.java]
        editorViewModel = editorVm

        val libraryVm = ViewModelProvider(
            this,
            object : ViewModelProvider.Factory {
                @Suppress("UNCHECKED_CAST")
                override fun <T : ViewModel> create(modelClass: Class<T>): T =
                    RecipeLibraryViewModel(savedRecipes) as T
            },
        )[RecipeLibraryViewModel::class.java]
        recipeLibraryViewModel = libraryVm

        val editorAsset = EditorAsset(
            id = scopedAssetId,
            checksum = request.checksum,
            fileName = request.fileName,
            previewUrl = Uri.fromFile(originalFile).toString(),
            apiKey = "",
            fileCreatedAt = request.fileCreatedAt,
        )

        val embeddedHost = EmbeddedExportHost(
            canUploadToImmich = request.canUploadToImmich,
        ) { _, jpeg, fileName, recipe, lookFingerprint ->
            withContext(Dispatchers.IO) {
                val exportedJpeg = File(outputDir, "edited_${UUID.randomUUID()}.jpg")
                jpeg.copyTo(exportedJpeg, overwrite = true)
                val normalizedRecipe = recipe.copy(assetId = request.assetId)
                val encodedRecipe = EmbeddedRecipeJson.encodeToString(
                    eu.studio742.imago.core.model.EditRecipe.serializer(),
                    normalizedRecipe,
                )
                writeAtomically(outRecipeFile, encodedRecipe.toByteArray(Charsets.UTF_8))

                withContext(Dispatchers.Main) {
                    resultDelivered = true
                    val result = ImagoEditorResult(
                        ImagoEditorResult.STATUS_EXPORTED,
                        exportedJpeg.absolutePath,
                        fileName,
                        outRecipeFile.absolutePath,
                        lookFingerprint,
                        false,
                        null,
                    )
                    setResult(Activity.RESULT_OK, ImagoEditorLauncher.createResultIntent(result))
                    finish()
                }
            }
            null
        }

        val shareTarget = EmbeddedFileProviderShare(this)
        val palette = if (request.darkMode) ImagoDarkPalette else ImagoLightPalette

        setContent {
            val systemLocale = LocalConfiguration.current.locales[0]
            ProvideAppLanguage(LanguagePreference.SYSTEM, systemLocale) {
                ImagoTheme(palette = palette) {
                    CompositionLocalProvider(
                        LocalEmbeddedExportHost provides embeddedHost,
                        LocalEditedShare provides shareTarget,
                        LocalEditorViewModelFactory provides { editorVm },
                        LocalRecipeLibraryViewModelFactory provides { libraryVm },
                    ) {
                        EditorRoute(
                            asset = editorAsset,
                            onBack = { finishWithBack(request) },
                            viewModel = editorVm,
                        )
                    }
                }
            }
        }
    }

    private fun finishWithBack(request: ImagoEditorRequest) {
        if (resultDelivered) {
            finish()
            return
        }
        val vm = editorViewModel
        val repo = recipeRepository
        val outFile = outputRecipeFile
        vm?.saveNow()

        val currentRecipe = vm?.state?.value?.recipe
        if (vm != null && repo != null && outFile != null && currentRecipe != null) {
            val currentLook = currentRecipe.lookFingerprint()
            val hasChanges = currentRecipe.changesTheImage()
            val changedFromInitial = if (repo.hasInitialRecipe) {
                currentLook != repo.initialLookFingerprint
            } else {
                hasChanges || repo.wasSavedInSession
            }
            if (changedFromInitial) {
                val cleared = repo.hasInitialRecipe && !hasChanges
                if (!cleared) {
                    val normalized = currentRecipe.copy(assetId = request.assetId)
                    val encoded = EmbeddedRecipeJson.encodeToString(
                        eu.studio742.imago.core.model.EditRecipe.serializer(),
                        normalized,
                    )
                    writeAtomically(outFile, encoded.toByteArray(Charsets.UTF_8))
                }
                resultDelivered = true
                setResult(
                    Activity.RESULT_OK,
                    ImagoEditorLauncher.createResultIntent(
                        ImagoEditorResult(
                            ImagoEditorResult.STATUS_RECIPE_SAVED,
                            null,
                            null,
                            if (cleared) null else outFile.absolutePath,
                            currentLook,
                            cleared,
                            null,
                        ),
                    ),
                )
                finish()
                return
            }
        }

        resultDelivered = true
        setResult(
            Activity.RESULT_CANCELED,
            ImagoEditorLauncher.createResultIntent(
                ImagoEditorResult(
                    ImagoEditorResult.STATUS_CANCELLED,
                    null,
                    null,
                    null,
                    null,
                    false,
                    null,
                ),
            ),
        )
        finish()
    }

    private fun finishWithError(message: String) {
        resultDelivered = true
        setResult(
            Activity.RESULT_CANCELED,
            ImagoEditorLauncher.createResultIntent(
                ImagoEditorResult(
                    ImagoEditorResult.STATUS_ERROR,
                    null,
                    null,
                    null,
                    null,
                    false,
                    message,
                ),
            ),
        )
        finish()
    }

    override fun finish() {
        super.finish()
        val transitionScale = try {
            Settings.Global.getFloat(
                contentResolver,
                Settings.Global.TRANSITION_ANIMATION_SCALE,
                1.0f,
            )
        } catch (_: Exception) {
            1.0f
        }
        if (transitionScale <= 0f) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(
                Activity.OVERRIDE_TRANSITION_CLOSE,
                R.anim.imago_host_reenter,
                R.anim.imago_editor_exit,
            )
        } else {
            @Suppress("DEPRECATION")
            overridePendingTransition(R.anim.imago_host_reenter, R.anim.imago_editor_exit)
        }
    }
}
