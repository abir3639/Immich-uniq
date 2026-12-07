# Immich + IMAGO Embedded Editor Architecture

This workspace integrates the actual **IMAGO** photo editor (`imago/`, AGPL-3.0) directly into the **Immich** Android mobile client (`immich/mobile/`, AGPL-3.0) as an embedded native Android library (`eu.studio742.imago:editor-embed`), producing a single installable Android application (`app.alextran.immich.photoeditor`, `"Immich Photo Editor"`) with a single Immich login and no backend modifications.

## 1. High-Level Integration Topology

```text
+-----------------------------------------------------------------------------------+
| Immich Flutter App (immich/mobile, Dart)                                          |
|                                                                                   |
|  EditAssetAction (Android single owned RemoteAsset OR non-animated/non-motion UI) |
|         |                                                                         |
|         v                                                                         |
|  ImagoEditorService                                                               |
|   - Resolves derived assets back to original via ImagoRecipeRepository (Drift v38)|
|   - Stages local StorageRepository copy OR streams GET /assets/{id}/original      |
|     ?edited=false into 256 MB LRU cache (cacheDir/imago_originals)                |
|   - Calls Pigeon HostApi: ImagoEditorHostApi.openEditor(ImagoEditRequest)         |
+-----------------------------------------+-----------------------------------------+
                                          | Pigeon MethodChannel + large-file IPC
                                          v
+-----------------------------------------------------------------------------------+
| Immich Android Host (app.alextran.immich.photoeditor, Kotlin)                     |
|                                                                                   |
|  ImagoEditorPlugin                                                                |
|   - Confines paths to cacheDir / filesDir                                         |
|   - Guards single active editor session                                           |
|   - Writes/reads initial & returned recipe JSON via cacheDir/imago_ipc/<uuid>/    |
|   - Launches Pure-Java facade -> ImagoEditorLauncher.createIntent(...)            |
+-----------------------------------------+-----------------------------------------+
                                          | Explicit Intent (file paths only)
                                          v
+-----------------------------------------------------------------------------------+
| Embedded IMAGO Library (imago/editor-embed -> eu.studio742.imago:editor-embed)    |
|                                                                                   |
|  ImagoEditorActivity (Jetpack Compose, OpenGL ES 3.0 GLSurfaceView, LibRaw 0.22.2)|
|   - ImagoEmbedRuntime (idempotent RecipeRenderCache, WorkingCopies, Coil decoder) |
|   - EmbeddedRepositories:                                                         |
|       * FileRecipeRepository / JsonSavedRecipeRepository                          |
|       * LocalFileOriginalSource / NoOpDerivedAssetRepository / EmbeddedImmichGateway
|       * SharedPrefsEditorConfiguration / EmbeddedFileProviderShare                |
|   - Renders actual EditorRoute + full-resolution EXIF-preserving JPEG export      |
+-----------------------------------------------------------------------------------+
```

## 2. Module & Gradle Composite Build Design

- **IMAGO Library Extraction (`imago/editor-embed`)**:
  - Uses IMAGO's actual `:core:model`, `:core:editor-contracts`, `:core:raw` (C++/JNI LibRaw `0.22.2`), `:core:render` (OpenGL ES 3.0 `#version 300 es` pipeline + Coil `RawPhotoDecoder`), `:core:interchange` (`.imago`, `.xmp`, `.lrtemplate`, `.cube`), `:core:designsystem`, `:core:ml`, and `:feature:editor` modules directly.
  - Exposes a **pure Java** public facade (`ImagoEditorRequest`, `ImagoEditorResult`, `ImagoEditorLauncher` in `imago/editor-embed/src/main/java/eu/studio742/imago/embed/`) so Immich's Kotlin compiler (`2.4.10`) never suffers binary metadata cross-version mismatches with IMAGO's internal Kotlin classes.
  - Registers scoped `FileProvider` subclasses (`ImagoFileProvider` on `${applicationId}.imago.fileprovider` and `ImagoRecipeShareFileProvider` on `${applicationId}.share`) in `imago/editor-embed/src/main/AndroidManifest.xml` to avoid authority collisions with Immich's `flutter.share_provider` and `androidx.core.content.FileProvider`.
  - Ships `imago/editor-embed/consumer-rules.pro` keeping Java facade classes, `eu.studio742.imago.core.raw.**` JNI signatures, `ai.onnxruntime.**`, and `kotlinx.serialization` serializers under R8 release minification.
- **Immich Composite Build (`immich/mobile/android/`)**:
  - `settings.gradle` includes `includeBuild("../../../imago")` substituting `eu.studio742.imago:editor-embed` with `:editor-embed`.
  - Toolchain alignment in `settings.gradle`, `gradle/libs.versions.toml`, and `build.gradle`:
    - Gradle `8.14.3`, AGP `8.13.2`, Kotlin `2.4.10`, KSP `2.3.12`, `kotlin-metadata-jvm` forced to `2.4.10` (`org.jetbrains.kotlin.plugin.serialization` kept at `2.1.0` for `background_downloader`).
    - `com.android.library` subprojects (such as legacy Flutter plugins `bonsoir_android` and `fluttertoast` declaring `compileSdk 33`) are lifted to `compileSdk = 36` via `androidComponents.finalizeDsl` in `android/build.gradle` so AGP `8.13.2` release AAR metadata checks pass.
    - `com.squareup.okhttp3:okhttp` forced to `4.12.0` in `app/build.gradle`.
    - `AndroidManifest.xml` declares `<uses-feature android:glEsVersion="0x00030000" android:required="false" />`.

## 3. Data Flow, Offline Resilience, Stacking, and Sync

1. **Entry Point (`immich/mobile/lib/presentation/actions/edit_asset.action.dart`)**:
   - On Android (`CurrentPlatform.isAndroid`), enables the Edit action for either a single owned editable `RemoteAsset` or a single non-animated, non-motion `LocalAsset` image, routing directly to `ImagoEditorService.editAsset`. Non-Android platforms keep `EditImageRoute` unchanged.
2. **Original File Staging (`ImagoEditorService`)**:
   - Local assets copy directly via `StorageRepository.getFileForAsset`; remote assets stream `GET {serverEndpoint}/assets/{id}/original?edited=false` through Immich's authenticated `NetworkRepository.client` (`OkHttpClient`) into `cacheDir/imago_originals/` managed by a 256 MB LRU evictor.
3. **IPC Without `TransactionTooLargeException` (`ImagoEditorPlugin.kt`)**:
   - Recipe JSON strings (initial and updated) are written to UTF-8 temp files inside `cacheDir/imago_ipc/<sessionId>/` and passed across the `Activity` boundary by file path inside `ImagoEditorRequest` / `ImagoEditorResult`.
   - `ImagoEditorPlugin` rejects paths outside `cacheDir`/`filesDir`, allows only one concurrent editor session, and logs zero credentials or tokens.
4. **Upload, Checksum, Offline Queue, and Stacking**:
   - Exported full-resolution JPEGs are hashed (`SHA-1` base64 `x-immich-checksum`), assigned a deterministic `deviceAssetId` (`imago-edit-<cleanBaseId>-<shortLook>`), and persisted with a JSON manifest under `appSupportDir/imago_pending_uploads/<session>/`.
   - When authenticated/online, `UploadRepository.uploadFile` uploads to stock `POST /assets`. If offline or upload fails with a retryable error, the manifest + JPEG remain queued and automatically retry on app resume via `AppLifeCycleProvider` (`retryPendingUploads()`).
   - Identical consecutive exports matching `exportedLook` + non-null `derivedAssetId` skip duplicate uploads.
   - Stacking via `AssetService.stack` (`POST /stacks`) handles all three cases without mutating or deleting originals:
     - **Case A (unstacked original)** & **Case B (original is stack primary)**: `[newRemoteId, originalRemoteId]` (newly exported edit becomes primary cover).
     - **Case C (original is non-primary child in an existing stack)**: `[newRemoteId, primaryAssetId, originalRemoteId]`.
5. **Recipe Persistence & Cross-Device Sync (No Backend Changes)**:
   - **Local Drift v38 (`imago_recipe_entity`)**: Stores `assetId`, `recipeJson`, `lookFingerprint`, `exportedLook`, `derivedAssetId`, `updatedAt`, and `pendingSync`, with index `idx_imago_recipe_derived_asset_id`.
   - **Remote Metadata (`imago-recipe` key)**: Syncs JSON payloads `<= 512 KB` via stock `AssetsApi.updateAssetMetadata` (`PUT /assets/{id}/metadata`) and `deleteAssetMetadata`, and ingests server delta sync events in `SyncStreamRepository.updateAssetsMetadataV1` / `deleteAssetsMetadataV1`.

## 4. Coexistence, Licensing & Trademark Separation

- **Application ID & Label**: `app.alextran.immich.photoeditor` (`"Immich Photo Editor"`) coexists cleanly alongside official Immich (`app.alextran.immich`) and standalone IMAGO (`eu.studio742.imago`).
- **Signing**: Dedicated release keystore (`immich/mobile/android/imago-release.keystore` configured via git-ignored `key.properties`), verified as v2 signed with certificate DN `CN=Immich Photo Editor, OU=Community, O=ImmichImago, L=Local, ST=Local, C=US`.
- **Licensing**: Both upstream repositories are AGPL-3.0; `COPYRIGHT.LibRaw` and `LICENSE.LibRaw.CDDL` remain bundled under APK `assets/` per LibRaw attribution requirements.
