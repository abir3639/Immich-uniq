package eu.studio742.imago.feature.editor

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.IntOffset
import eu.studio742.imago.core.designsystem.EditorOverlayMotionSpec
import eu.studio742.imago.core.designsystem.ImagoMotion
import eu.studio742.imago.core.designsystem.LocalReducedMotion
import eu.studio742.imago.core.designsystem.imagoSpring
import eu.studio742.imago.core.designsystem.imagoTween
import eu.studio742.imago.core.designsystem.rememberEditorOverlayMotionSpec

/**
 * Reusable directional content transition container for editor sheets, tool panels,
 * and future AI modules (AI Enhance, Background Removal, Magic Eraser, Collage).
 */
@Composable
internal fun <T> EditorToolTransitionHost(
    targetState: T,
    modifier: Modifier = Modifier,
    directionOf: (from: T, to: T) -> Int = { _, _ -> 0 },
    label: String = "editorToolTransition",
    content: @Composable (T) -> Unit,
) {
    val reducedMotion = LocalReducedMotion.current
    val slideSpec = imagoSpring<IntOffset>(
        stiffness = ImagoMotion.SpringSnappyStiffness,
        dampingRatio = ImagoMotion.SpringSnappyDampingRatio,
    )
    val enterFade = imagoTween<Float>(ImagoMotion.Fast)
    val exitFade = imagoTween<Float>(ImagoMotion.Instant)

    AnimatedContent(
        targetState = targetState,
        modifier = modifier,
        label = label,
        transitionSpec = {
            if (reducedMotion) {
                ContentTransform(fadeIn(enterFade), fadeOut(exitFade))
            } else {
                val dir = directionOf(initialState, targetState)
                if (dir == 0) {
                    (fadeIn(enterFade) + slideInHorizontally(slideSpec) { it / 16 }) togetherWith
                        (fadeOut(exitFade) + slideOutHorizontally(slideSpec) { -it / 16 })
                } else {
                    (fadeIn(enterFade) + slideInHorizontally(slideSpec) { dir * (it / 8) }) togetherWith
                        (fadeOut(exitFade) + slideOutHorizontally(slideSpec) { -dir * (it / 8) })
                }
            }
        },
    ) { state ->
        content(state)
    }
}

/**
 * Contract for full-stage overlay surfaces (AI masks, magic eraser brush previews,
 * background cutouts, collage grids) sharing synchronized entry/exit motion and canvas framing.
 */
@Composable
internal fun EditorOverlayStageHost(
    visible: Boolean,
    modifier: Modifier = Modifier,
    motionSpec: EditorOverlayMotionSpec = rememberEditorOverlayMotionSpec(),
    content: @Composable BoxScope.() -> Unit,
) {
    AnimatedVisibility(
        visible = visible,
        modifier = modifier,
        enter = motionSpec.enter,
        exit = motionSpec.exit,
    ) {
        Box(modifier = Modifier.fillMaxSize(), content = content)
    }
}
