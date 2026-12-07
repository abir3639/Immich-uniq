package eu.studio742.imago.embed

import android.content.Context
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.memory.MemoryCache
import eu.studio742.imago.core.data.WorkingCopies
import eu.studio742.imago.core.render.RawPhotoDecoder
import eu.studio742.imago.core.render.RecipeRenderCache
import okio.Path.Companion.toOkioPath
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Process-scoped one-time runtime setup for the embedded IMAGO editor.
 * Safe to invoke from [ImagoEditorActivity] even when the host Application does not configure Coil 3.
 */
internal object ImagoEmbedRuntime {
    private val initialized = AtomicBoolean(false)

    private const val RECIPE_RENDER_CACHE_BYTES = 100L * 1024L * 1024L
    private const val WORKING_COPIES_BYTES = 256L * 1024L * 1024L
    private const val IMAGE_DISK_CACHE_BYTES = 256L * 1024L * 1024L
    private const val MEMORY_CACHE_PERCENT = 0.25

    fun ensureInitialized(appContext: Context) {
        if (!initialized.compareAndSet(false, true)) return

        val cacheRoot = File(appContext.cacheDir, "imago_embed_cache").apply { mkdirs() }
        RecipeRenderCache.install(
            directory = File(cacheRoot, "recipe_renders").toOkioPath(),
            maxSizeBytes = RECIPE_RENDER_CACHE_BYTES,
        )
        WorkingCopies.install(
            folder = File(cacheRoot, "originals"),
            limitBytes = WORKING_COPIES_BYTES,
        )
        SingletonImageLoader.setSafe { platformContext ->
            ImageLoader.Builder(platformContext)
                .components {
                    add(RawPhotoDecoder.Factory())
                }
                .memoryCache {
                    MemoryCache.Builder()
                        .maxSizePercent(platformContext, MEMORY_CACHE_PERCENT)
                        .build()
                }
                .diskCache {
                    DiskCache.Builder()
                        .directory(File(cacheRoot, "image_cache").toOkioPath())
                        .maxSizeBytes(IMAGE_DISK_CACHE_BYTES)
                        .build()
                }
                .build()
        }
    }
}
