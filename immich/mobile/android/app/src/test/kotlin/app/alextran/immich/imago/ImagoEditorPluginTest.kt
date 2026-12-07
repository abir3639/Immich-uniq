package app.alextran.immich.imago

import eu.studio742.imago.embed.ImagoEditorResult
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class ImagoEditorPluginTest {
  @get:Rule
  val tempFolder = TemporaryFolder()

  @Test
  fun resolveAllowedInputFile_acceptsFileInsideCacheDir() {
    val cacheDir = tempFolder.newFolder("cache")
    val filesDir = tempFolder.newFolder("files")
    val image = File(cacheDir, "imago_originals/photo.dng").apply {
      parentFile!!.mkdirs()
      writeBytes(byteArrayOf(1, 2, 3))
    }

    val resolved = ImagoEditorPlugin.resolveAllowedInputFile(image.absolutePath, listOf(cacheDir, filesDir))
    assertNotNull(resolved)
    assertEquals(image.canonicalFile, resolved)
  }

  @Test
  fun resolveAllowedInputFile_rejectsPathTraversalOutsideAllowedRoots() {
    val cacheDir = tempFolder.newFolder("cache")
    val outsideDir = tempFolder.newFolder("outside")
    val secretFile = File(outsideDir, "secret.txt").apply { writeText("nope") }
    val traversal = "${cacheDir.absolutePath}${File.separator}..${File.separator}outside${File.separator}secret.txt"

    val resolved = ImagoEditorPlugin.resolveAllowedInputFile(traversal, listOf(cacheDir))
    assertNull(resolved)
    assertTrue(secretFile.exists())
  }

  @Test
  fun buildNativeRequest_copiesFieldsWithoutAlteringPaths() {
    val sessionDir = tempFolder.newFolder("ipc")
    val pigeonReq = ImagoEditRequest(
      assetId = "asset-123",
      originalFilePath = "/cache/orig.jpg",
      fileName = "IMG_001.JPG",
      checksum = "abc",
      fileCreatedAt = "2026-01-01T00:00:00Z",
      initialRecipeJson = "{\"schemaVersion\":1}",
      darkMode = true,
      canUploadToImmich = true,
      originalWidth = 4000L,
      originalHeight = 3000L,
      exifOrientation = "6",
    )

    val nativeReq = ImagoEditorPlugin.buildNativeRequest(
      pigeonReq,
      "/cache/orig.jpg",
      File(sessionDir, "recipe_in.json").absolutePath,
      sessionDir,
    )

    assertEquals("asset-123", nativeReq.assetId)
    assertEquals(4000, nativeReq.originalWidth)
    assertEquals(3000, nativeReq.originalHeight)
    assertEquals("6", nativeReq.exifOrientation)
    assertTrue(nativeReq.darkMode)
    assertTrue(nativeReq.canUploadToImmich)
  }

  @Test
  fun mapResultToResponse_readsRecipeAndRetainsExportedJpegOnlyOnExported() {
    val sessionDir = tempFolder.newFolder("session")
    val recipeIn = File(sessionDir, "recipe_in.json").apply { writeText("{}") }
    val recipeOut = File(sessionDir, "recipe_out.json").apply { writeText("{\"tone\":{\"exposure\":1.0}}") }
    val jpegFile = File(sessionDir, "edited.jpg").apply { writeBytes(byteArrayOf(9, 8, 7)) }

    val exported = ImagoEditorPlugin.mapResultToResponse(
      ImagoEditorResult(
        ImagoEditorResult.STATUS_EXPORTED,
        jpegFile.absolutePath,
        "IMG_001_imago.jpg",
        recipeOut.absolutePath,
        "look-sha",
        false,
        null,
      ),
      sessionDir,
    )

    assertEquals(ImagoEditorResult.STATUS_EXPORTED, exported.status)
    assertEquals("{\"tone\":{\"exposure\":1.0}}", exported.recipeJson)
    assertEquals(jpegFile.absolutePath, exported.exportedJpegPath)
    assertFalse(recipeIn.exists())
    assertFalse(recipeOut.exists())
    assertTrue(jpegFile.exists())

    val cancelSession = tempFolder.newFolder("cancelSession")
    File(cancelSession, "recipe_in.json").writeText("{}")
    val cancelled = ImagoEditorPlugin.mapResultToResponse(
      ImagoEditorResult(
        ImagoEditorResult.STATUS_CANCELLED,
        null,
        null,
        null,
        null,
        false,
        null,
      ),
      cancelSession,
    )
    assertEquals(ImagoEditorResult.STATUS_CANCELLED, cancelled.status)
    assertFalse(cancelSession.exists())
  }
}
