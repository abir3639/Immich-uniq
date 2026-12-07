package eu.studio742.imago.core.designsystem

import eu.studio742.imago.core.designsystem.i18n.UiText
import java.io.File

/**
 * Minimal share-sheet target used by the editor and library selection.
 */
interface EditorShareTarget {
    suspend fun prepare(): File?
    fun deliver(files: List<File>, mimeType: String): UiText?
}
