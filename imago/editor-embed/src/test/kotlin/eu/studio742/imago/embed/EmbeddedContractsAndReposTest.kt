package eu.studio742.imago.embed

import eu.studio742.imago.core.model.BuiltInRecipeMark
import eu.studio742.imago.core.model.EditRecipe
import eu.studio742.imago.core.model.SavedRecipe
import eu.studio742.imago.core.model.Tone
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class EmbeddedContractsAndReposTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    private fun sampleRecipe(assetId: String = "asset-1", exposure: Float = 0.75f) = EditRecipe(
        assetId = assetId,
        originalChecksum = "chk-1",
        createdAt = "2026-01-01T00:00:00Z",
        updatedAt = "2026-01-01T00:00:00Z",
        tone = Tone(exposure = exposure),
    )

    @Test
    fun fileRecipeRepository_readsInitialAndRebindsAssetId() = runBlocking {
        val initialFile = File(tempFolder.root, "recipe_in.json")
        val outputFile = File(tempFolder.root, "recipe_out.json")
        initialFile.writeText(
            EmbeddedRecipeJson.encodeToString(EditRecipe.serializer(), sampleRecipe(assetId = "original-id")),
        )

        val repo = FileRecipeRepository(initialFile, outputFile)
        assertTrue(repo.hasInitialRecipe)

        val loaded = repo.get("opened:original-id")
        assertNotNull(loaded)
        assertEquals("opened:original-id", loaded!!.assetId)
        assertEquals(0.75f, loaded.tone.exposure, 0.0001f)
    }

    @Test
    fun fileRecipeRepository_writesAtomicallyAndTracksSessionSave() = runBlocking {
        val outputFile = File(tempFolder.root, "nested/recipe_out.json")
        val repo = FileRecipeRepository(null, outputFile)
        assertFalse(repo.hasInitialRecipe)
        assertNull(repo.get("opened:a1"))

        val updated = sampleRecipe(assetId = "opened:a1", exposure = 1.25f)
        repo.save(updated)

        assertTrue(repo.wasSavedInSession)
        assertTrue(outputFile.isFile)
        val decoded = EmbeddedRecipeJson.decodeFromString(EditRecipe.serializer(), outputFile.readText())
        assertEquals(1.25f, decoded.tone.exposure, 0.0001f)
        assertFalse(File(outputFile.parentFile, "${outputFile.name}.tmp").exists())
    }

    @Test
    fun jsonSavedRecipeRepository_persistsPresetsAndBuiltInMarks() = runBlocking {
        val storeDir = File(tempFolder.root, "saved")
        val repo = JsonSavedRecipeRepository(storeDir)

        val saved = SavedRecipe(
            id = "preset-1",
            name = "Warm Film",
            collection = "Custom",
            recipe = sampleRecipe(assetId = "recipe", exposure = 0.4f),
            createdAt = "2026-01-01T00:00:00Z",
            updatedAt = "2026-01-01T00:00:00Z",
            isFavorite = true,
        )
        repo.save(saved)
        repo.saveBuiltInMark(BuiltInRecipeMark(id = "builtin-1", isFavorite = true))

        val loadedList = repo.list()
        assertEquals(1, loadedList.size)
        assertEquals("Warm Film", loadedList.single().name)
        assertEquals(0.4f, loadedList.single().recipe.tone.exposure, 0.0001f)
        assertTrue(repo.builtInMarks().single().isFavorite)

        repo.delete("preset-1")
        assertTrue(repo.list().isEmpty())
    }

    @Test
    fun localFileOriginalSource_copiesOriginalWithoutModifyingSource() = runBlocking {
        val original = File(tempFolder.root, "photo.dng").apply {
            writeBytes(byteArrayOf(1, 2, 3, 4, 5))
        }
        val dest = File(tempFolder.root, "copy/out.dng")
        val source = LocalFileOriginalSource(
            originalFile = original,
            assetId = "opened:a1",
            fileName = "photo.dng",
            checksum = "chk-1",
            fileCreatedAt = "2026-01-01T00:00:00Z",
            width = 4000,
            height = 3000,
            orientation = "6",
        )

        source.downloadOriginal("opened:a1", dest)
        assertTrue(dest.isFile)
        assertEquals(original.readBytes().toList(), dest.readBytes().toList())

        val detail = source.assetDetail("opened:a1")
        assertEquals(4000, detail.exif.imageWidth)
        assertEquals("6", detail.exif.orientation)
    }

    @Test
    fun launcherResult_parsesNullIntentOnCancelCleanly() {
        val cancelled = ImagoEditorLauncher.parseResult(android.app.Activity.RESULT_CANCELED, null)
        assertEquals(ImagoEditorResult.STATUS_CANCELLED, cancelled.status)
        assertNull(cancelled.exportedJpegPath)
    }
}
