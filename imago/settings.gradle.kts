pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "ImmichRoom"

include(
    ":app",
    ":core:model",
    ":core:editor-contracts",
    ":core:render",
    ":core:raw",
    ":core:ml",
    ":core:immich",
    ":core:data",
    ":core:designsystem",
    ":core:composition",
    ":core:interchange",
    ":core:sync",
    ":core:sync-supabase",
    ":feature:library",
    ":feature:detail",
    ":feature:editor",
    ":editor-embed",
    ":feature:composer",
    ":feature:account",
    ":feature:shell",
    // Kotlin puro, partilhado com a app desktop.
    ":shared:sync-protocol",
    // The IMAGO app for Windows (Compose Desktop). Run it with `gradlew :desktop:run`.
    ":desktop",
)
