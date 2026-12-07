package eu.studio742.imago.feature.shell

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.hilt.navigation.compose.hiltViewModel
import dagger.hilt.android.lifecycle.HiltViewModel
import eu.studio742.imago.core.data.ConfigurationRepository
import eu.studio742.imago.feature.editor.LocalEditorViewModelFactory
import eu.studio742.imago.feature.editor.LocalRecipeLibraryViewModelFactory
import javax.inject.Inject

@HiltViewModel
class HiltShellViewModel @Inject constructor(configuration: ConfigurationRepository) : ShellViewModel(configuration)

@Composable
actual fun shellViewModel(): ShellViewModel = hiltViewModel<HiltShellViewModel>()

@Composable
internal actual fun ProvidePlatformEditorViewModels(content: @Composable () -> Unit) {
    CompositionLocalProvider(
        LocalEditorViewModelFactory provides { hiltViewModel<HiltEditorViewModel>() },
        LocalRecipeLibraryViewModelFactory provides { hiltViewModel<HiltRecipeLibraryViewModel>() },
        content = content,
    )
}
