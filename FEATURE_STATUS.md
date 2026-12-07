# Feature & Verification Status

## 1. Implemented & Automated-Test / Build-Verified Features

- **Actual IMAGO Editor Embedded as Android Library (`imago/editor-embed`)**:
  - Preserves IMAGO's `EditorRoute`, Jetpack Compose UI, OpenGL ES 3.0 shader renderer (`#version 300 es`), adjustment panels, tone curves, HSL/color grading, LUTs, manual/radial/linear/brush/luminance/color-range masks, healing/retouch, crop/geometry/Upright, `.imago`/`.xmp`/`.lrtemplate`/`.cube` interchange, Edit Reels, and full-resolution EXIF-preserving JPEG export.
  - Compiles and passes debug/release library builds, lint, and unit tests (`:core:editor-contracts:test`, `:core:render:testDebugUnitTest`, `:editor-embed:testDebugUnitTest`).
- **LibRaw `0.22.2` Native RAW Pipeline**:
  - Built and packaged `libimago_raw.so` across `arm64-v8a`, `armeabi-v7a`, and `x86_64` alongside `assets/LibRaw-0.22.2.zip`, `COPYRIGHT.LibRaw`, and `LICENSE.LibRaw.CDDL` in the release APK.
- **Flutter <-> Android Native Bridge (Pigeon + Pure Java Facade)**:
  - `ImagoEditorHostApi.openEditor` passes file-backed recipe IPC (`cacheDir/imago_ipc/<uuid>/`) to `ImagoEditorPlugin`, confines paths strictly inside `cacheDir`/`filesDir`, guards against concurrent editor sessions, and logs zero auth credentials.
  - Verified by Android JVM unit tests (`:app:testDebugUnitTest`).
- **Immich Edit Button Integration (`EditAssetAction`)**:
  - On Android (`CurrentPlatform.isAndroid`), launches IMAGO for any single owned editable `RemoteAsset` or single non-animated, non-motion `LocalAsset` image. Non-Android targets preserve `EditImageRoute`.
  - Verified by widget tests (`test/unit/presentation/actions/edit_action_test.dart`) under both `TargetPlatform.android` and `TargetPlatform.iOS`.
- **Original Staging, Duplicate Prevention, Checksum Upload, Offline Retry, Stacking & Recipe Sync**:
  - 256 MB LRU staging cache (`cacheDir/imago_originals/`), SHA-1 base64 `x-immich-checksum`, deterministic `deviceAssetId`, duplicate-look upload avoidance, offline queue under `supportDir/imago_pending_uploads/` retried on resume, non-destructive stacking (`AssetService.stack`), Drift v38 `imago_recipe_entity` persistence, and stock server metadata sync under key `'imago-recipe'` (`<= 512 KB`).
  - Verified by `migration_test.dart`, `imago_recipe_repository_test.dart`, and `imago_editor_service_test.dart` (`+734` Flutter/Drift tests passing, `dart analyze` exit `0`).
- **Signed Standalone Release APK (`app.alextran.immich.photoeditor`)**:
  - Built via `flutter build apk --release` (R8 enabled, `220,461,625` bytes), verified with `apksigner` (APK Signature Scheme v2, `CN=Immich Photo Editor`), `aapt2` (`minSdkVersion: 26`, `targetSdkVersion: 36`, label `"Immich Photo Editor"`), manifest check (`ImagoEditorActivity`, `ImagoFileProvider`, `ImagoRecipeShareFileProvider`, `largeHeap=true`, OpenGL ES 3.0 `uses-feature`), and native `.so` inspection (`arm64-v8a`, `armeabi-v7a`, `x86_64`).

## 2. Not Runtime-Tested on Physical Hardware / Emulator in This Session

- **Live On-Device Interactive Smoke Test (`adb devices`)**:
  - `adb devices -l` reported zero connected physical Android devices or emulators in this environment.
  - Consequently, interactive on-device OpenGL ES 3.0 rendering, touch/gesture editing, RAW decode performance on device hardware, R8 runtime reflection behavior on Android ART, and end-to-end upload/stacking against a live Immich server instance have **not** been executed on hardware here.

## 3. Intentionally Scoped / Unsupported Features in Embedded Mode

- **Bundled AI Mask ONNX Weights (`GeneratedMaskTools(null)`)**:
  - IMAGO's optional neural segmentation weights (`u2netp.onnx` / `sky_base.onnx`) are not bundled in the upstream repository and therefore default to `null` (`GeneratedMaskTools(null)`), meaning Subject/Sky auto-masking requires external model files while all manual/parametric masks (brush, radial, linear gradient, luminance/color range) operate normally.
  - `libonnxruntime.so` and `libonnxruntime4j_jni.so` are packaged only for `arm64-v8a` in upstream ONNX Runtime AAR packaging used here (not `armeabi-v7a` or `x86_64`).
- **Standalone IMAGO Server Accounts, Library Browser & Billing/Community Publishing**:
  - Intentionally disabled (`LocalEmbeddedExportHost`, `NoOpDerivedAssetRepository`, `EmbeddedImmichGateway`) because Immich owns library browsing, authentication, asset storage, and uploads in single-login merged mode.
- **Motion Photos & Animated Images**:
  - Excluded from Android `EditAssetAction` selection (`!asset.isMotionPhoto && !asset.isAnimatedImage`) to avoid stripping embedded video/animation frames.
- **Non-Android Targets (iOS / Desktop / Web)**:
  - IMAGO Android library integration applies solely to Android; iOS retains Immich's upstream `EditImageRoute`.
