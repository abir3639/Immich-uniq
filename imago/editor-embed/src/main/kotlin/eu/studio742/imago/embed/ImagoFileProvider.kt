package eu.studio742.imago.embed

import androidx.core.content.FileProvider

/**
 * Custom [FileProvider] subclasses isolate IMAGO's embed authorities from any FileProviders
 * registered by Flutter plugins inside the host application.
 */
class ImagoFileProvider : FileProvider()

class ImagoRecipeShareFileProvider : FileProvider()
