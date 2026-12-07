package app.alextran.immich.imago

import android.app.Activity
import android.app.ActivityOptions
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log
import app.alextran.immich.R
import eu.studio742.imago.embed.ImagoEditorLauncher
import eu.studio742.imago.embed.ImagoEditorRequest
import eu.studio742.imago.embed.ImagoEditorResult
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.util.UUID

/**
 * Pigeon host handler bridging Immich Flutter to IMAGO's native [ImagoEditorLauncher] Activity.
 * Registered only on UI [MainActivity] (never on background worker engines).
 */
class ImagoEditorPlugin :
  FlutterPlugin,
  ActivityAware,
  PluginRegistry.ActivityResultListener,
  ImagoEditorHostApi {

  private data class PendingSession(
    val sessionDir: File,
    val callback: (Result<ImagoEditResponse>) -> Unit,
  )

  private var context: Context? = null
  private var activityBinding: ActivityPluginBinding? = null
  private var activity: Activity? = null
  private val sessionLock = Any()
  private var pendingSession: PendingSession? = null

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    context = binding.applicationContext
    ImagoEditorHostApi.setUp(binding.binaryMessenger, this)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    ImagoEditorHostApi.setUp(binding.binaryMessenger, null)
    context = null
    finishPendingWithCancelled()
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activityBinding = binding
    activity = binding.activity
    binding.addActivityResultListener(this)
  }

  override fun onDetachedFromActivityForConfigChanges() {
    activityBinding?.removeActivityResultListener(this)
    activityBinding = null
    activity = null
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
    onAttachedToActivity(binding)
  }

  override fun onDetachedFromActivity() {
    activityBinding?.removeActivityResultListener(this)
    activityBinding = null
    activity = null
    finishPendingWithCancelled()
  }

  override fun openEditor(request: ImagoEditRequest, callback: (Result<ImagoEditResponse>) -> Unit) {
    val hostContext = context
    val hostActivity = activity
    if (hostContext == null || hostActivity == null) {
      callback(
        Result.success(
          ImagoEditResponse(
            status = ImagoEditorResult.STATUS_ERROR,
            recipeCleared = false,
            errorMessage = "Editor cannot be opened without a foreground Activity",
          ),
        ),
      )
      return
    }

    val allowedRoots = listOf(hostContext.cacheDir, hostContext.filesDir)
    val validatedInput = resolveAllowedInputFile(request.originalFilePath, allowedRoots)
    if (validatedInput == null) {
      callback(
        Result.success(
          ImagoEditResponse(
            status = ImagoEditorResult.STATUS_ERROR,
            recipeCleared = false,
            errorMessage = "Original image file is unavailable or outside app-private storage",
          ),
        ),
      )
      return
    }

    val sessionDir = File(File(hostContext.cacheDir, IPC_DIR_NAME), UUID.randomUUID().toString())
    if (!sessionDir.exists() && !sessionDir.mkdirs()) {
      callback(
        Result.success(
          ImagoEditResponse(
            status = ImagoEditorResult.STATUS_ERROR,
            recipeCleared = false,
            errorMessage = "Unable to allocate editor IPC directory",
          ),
        ),
      )
      return
    }

    val initialRecipePath = try {
      val initialJson = request.initialRecipeJson
      if (!initialJson.isNullOrBlank()) {
        val recipeIn = File(sessionDir, RECIPE_IN_FILE)
        recipeIn.writeText(initialJson, Charsets.UTF_8)
        recipeIn.absolutePath
      } else {
        null
      }
    } catch (error: Exception) {
      Log.w(TAG, "Failed to write initial recipe file: ${error.javaClass.simpleName}")
      sessionDir.deleteRecursively()
      callback(
        Result.success(
          ImagoEditResponse(
            status = ImagoEditorResult.STATUS_ERROR,
            recipeCleared = false,
            errorMessage = "Unable to stage initial editing recipe",
          ),
        ),
      )
      return
    }

    synchronized(sessionLock) {
      if (pendingSession != null) {
        sessionDir.deleteRecursively()
        callback(
          Result.success(
            ImagoEditResponse(
              status = ImagoEditorResult.STATUS_ERROR,
              recipeCleared = false,
              errorMessage = "An editor session is already active",
            ),
          ),
        )
        return
      }
      pendingSession = PendingSession(sessionDir = sessionDir, callback = callback)
    }

    val nativeRequest = buildNativeRequest(request, validatedInput.absolutePath, initialRecipePath, sessionDir)
    val intent = ImagoEditorLauncher.createIntent(hostActivity, nativeRequest)
    val transitionScale = try {
      Settings.Global.getFloat(
        hostActivity.contentResolver,
        Settings.Global.TRANSITION_ANIMATION_SCALE,
        1.0f,
      )
    } catch (_: Exception) {
      1.0f
    }
    val launchOptions = if (transitionScale > 0f) {
      ActivityOptions.makeCustomAnimation(
        hostActivity,
        R.anim.imago_editor_enter,
        R.anim.imago_host_exit,
      ).toBundle()
    } else {
      null
    }
    try {
      hostActivity.startActivityForResult(intent, REQUEST_CODE_IMAGO_EDITOR, launchOptions)
    } catch (error: Exception) {
      Log.e(TAG, "Failed to launch IMAGO editor: ${error.javaClass.simpleName}")
      val cleared = synchronized(sessionLock) {
        val active = pendingSession
        pendingSession = null
        active
      }
      cleared?.sessionDir?.deleteRecursively()
      callback(
        Result.success(
          ImagoEditResponse(
            status = ImagoEditorResult.STATUS_ERROR,
            recipeCleared = false,
            errorMessage = error.message ?: "Failed to start native photo editor",
          ),
        ),
      )
    }
  }

  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != REQUEST_CODE_IMAGO_EDITOR) {
      return false
    }
    val completed = synchronized(sessionLock) {
      val active = pendingSession
      pendingSession = null
      active
    } ?: return false

    val parsed = ImagoEditorLauncher.parseResult(resultCode, data)
    val response = mapResultToResponse(parsed, completed.sessionDir)
    completed.callback(Result.success(response))
    return true
  }

  private fun finishPendingWithCancelled() {
    val active = synchronized(sessionLock) {
      val current = pendingSession
      pendingSession = null
      current
    } ?: return
    active.sessionDir.deleteRecursively()
    active.callback(
      Result.success(
        ImagoEditResponse(
          status = ImagoEditorResult.STATUS_CANCELLED,
          recipeCleared = false,
        ),
      ),
    )
  }

  companion object {
    private const val TAG = "ImagoEditorPlugin"
    private const val IPC_DIR_NAME = "imago_ipc"
    private const val RECIPE_IN_FILE = "recipe_in.json"
    private const val RECIPE_OUT_FILE = "recipe_out.json"
    const val REQUEST_CODE_IMAGO_EDITOR = 47420

    internal fun resolveAllowedInputFile(rawPath: String, allowedRoots: List<File>): File? {
      if (rawPath.isBlank()) return null
      val candidate = runCatching { File(rawPath).canonicalFile }.getOrNull() ?: return null
      val insideAllowedRoot = allowedRoots.any { root ->
        val canonicalRoot = runCatching { root.canonicalFile }.getOrNull() ?: return@any false
        candidate.path == canonicalRoot.path ||
          candidate.path.startsWith(canonicalRoot.path + File.separator)
      }
      if (!insideAllowedRoot) return null
      if (!candidate.isFile || !candidate.canRead()) return null
      return candidate
    }

    internal fun buildNativeRequest(
      request: ImagoEditRequest,
      validatedOriginalPath: String,
      initialRecipeFilePath: String?,
      sessionDir: File,
    ): ImagoEditorRequest = ImagoEditorRequest(
      request.assetId,
      validatedOriginalPath,
      request.fileName,
      request.checksum,
      request.fileCreatedAt,
      initialRecipeFilePath,
      sessionDir.absolutePath,
      request.darkMode,
      request.canUploadToImmich,
      request.originalWidth?.toInt(),
      request.originalHeight?.toInt(),
      request.exifOrientation,
    )

    internal fun mapResultToResponse(result: ImagoEditorResult, sessionDir: File): ImagoEditResponse {
      val recipeJson = result.recipeFilePath
        ?.takeIf { it.isNotBlank() }
        ?.let(::File)
        ?.takeIf { it.isFile && it.canRead() }
        ?.let { runCatching { it.readText(Charsets.UTF_8) }.getOrNull() }

      File(sessionDir, RECIPE_IN_FILE).delete()
      File(sessionDir, RECIPE_OUT_FILE).delete()
      if (result.status != ImagoEditorResult.STATUS_EXPORTED) {
        sessionDir.deleteRecursively()
      }

      return ImagoEditResponse(
        status = result.status,
        exportedJpegPath = result.exportedJpegPath,
        exportedFileName = result.exportedFileName,
        recipeJson = recipeJson,
        lookFingerprint = result.lookFingerprint,
        recipeCleared = result.recipeCleared,
        errorMessage = result.errorMessage,
      )
    }
  }
}
