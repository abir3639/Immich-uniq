-keepattributes *Annotation*

# Pure Java public facade & IPC contract
-keep class eu.studio742.imago.embed.ImagoEditorRequest { *; }
-keep class eu.studio742.imago.embed.ImagoEditorResult { *; }
-keep class eu.studio742.imago.embed.ImagoEditorLauncher { *; }
-keep class eu.studio742.imago.embed.ImagoEditorActivity { *; }
-keep class eu.studio742.imago.embed.ImagoFileProvider { *; }
-keep class eu.studio742.imago.embed.ImagoRecipeShareFileProvider { *; }

# Native JNI bridge for LibRaw
-keep class eu.studio742.imago.core.raw.** { *; }
-keepclasseswithmembernames class * {
    native <methods>;
}

# ONNX Runtime JNI bindings
-keep class ai.onnxruntime.** { *; }

# Kotlinx Serialization models & recipe JSON codecs
-keepclassmembers class eu.studio742.imago.core.model.** {
    *** Companion;
    kotlinx.serialization.KSerializer serializer(...);
}
-keepclassmembers class * {
    @kotlinx.serialization.Serializable *;
}
