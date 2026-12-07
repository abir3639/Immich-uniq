package eu.studio742.imago.core.designsystem

import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.unit.IntOffset

/**
 * True when the user turned off system animations.
 *
 * Provided at the top by [ImagoTheme] so there is not one read of `Settings.Global` per animation.
 * The value is read once per root composition; changing the setting on Android requires recreating
 * the activity, so there is no need to observe it.
 */
val LocalReducedMotion: ProvidableCompositionLocal<Boolean> = compositionLocalOf { false }

/** The system preference: the animation scale on Android, "Show animations" on Windows. */
@Composable
internal expect fun rememberSystemReducedMotion(): Boolean

/** The bars the system draws over the app take dark or light icons from the palette; Android only has them. */
@Composable
internal expect fun SystemBarsFollow(palette: ImagoUiPalette)

/**
 * A `tween` that collapses to [snap] with Reduce Motion on. The final state is always the same —
 * only the path disappears.
 */
@Composable
fun <T> imagoTween(durationMillis: Int = ImagoMotion.Fast): FiniteAnimationSpec<T> =
    if (LocalReducedMotion.current) snap() else tween(durationMillis)

@Composable
fun <T> imagoSpring(
    stiffness: Float = ImagoMotion.SpringSnappyStiffness,
    dampingRatio: Float = ImagoMotion.SpringSnappyDampingRatio,
    visibilityThreshold: T? = null,
): FiniteAnimationSpec<T> =
    if (LocalReducedMotion.current) {
        snap()
    } else {
        spring(
            dampingRatio = dampingRatio,
            stiffness = stiffness,
            visibilityThreshold = visibilityThreshold,
        )
    }

@Composable
fun <T> imagoAnimationSpec(durationMillis: Int = ImagoMotion.Default): AnimationSpec<T> =
    imagoTween(durationMillis)

/**
 * Reusable enter/exit motion specification for IMAGO editor overlays, tool sheets,
 * and future AI / collage tool panels (AI Enhance, Background Removal, Magic Eraser, Collage).
 */
@Immutable
data class EditorOverlayMotionSpec(
    val enter: EnterTransition,
    val exit: ExitTransition,
)

@Composable
fun rememberEditorOverlayMotionSpec(slideFractionDivisor: Int = 5): EditorOverlayMotionSpec {
    val reducedMotion = LocalReducedMotion.current
    if (reducedMotion) {
        return EditorOverlayMotionSpec(
            enter = fadeIn(tween(ImagoMotion.Instant)),
            exit = fadeOut(tween(ImagoMotion.Instant)),
        )
    }
    val offsetSpec = imagoSpring<IntOffset>(
        stiffness = ImagoMotion.SpringSheetStiffness,
        dampingRatio = ImagoMotion.SpringSheetDampingRatio,
    )
    return EditorOverlayMotionSpec(
        enter = fadeIn(tween(ImagoMotion.Fast)) + slideInVertically(offsetSpec) { it / slideFractionDivisor },
        exit = fadeOut(tween(ImagoMotion.Instant)) + slideOutVertically(offsetSpec) { it / slideFractionDivisor },
    )
}
