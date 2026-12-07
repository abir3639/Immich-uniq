# Build & Verification Guide

This document records the exact verified toolchains, Windows workarounds, test commands, and release APK build/inspection steps for the merged **Immich Photo Editor** (`immich` + `imago`).

## 1. Prerequisites & Toolchains (Verified on Windows)

- **JDK 21** (`C:\Program Files\Java\jdk-21.0.11`) for `immich/mobile` & `immich/mobile/android` (Gradle `8.14.3` + AGP `8.13.2`).
- **JDK 17** (`C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot`) when running standalone Gradle tasks inside `imago/`.
- **Android SDK** (`C:\Users\abdul\AppData\Local\Android\Sdk`): `platforms;android-36`, `build-tools;36.0.0`, `ndk;28.2.13676358` / `ndk;29.0.14206865`, `cmake;3.22.1`.
- **Flutter SDK** (`C:\src\flutter\bin`, `flutter config --jdk-dir="C:\Program Files\Java\jdk-21.0.11"`).
- **Rust + User-Space MSVC/Windows SDK Sysroot (`xwin`) + NASM**:
  - `xwin` (`0.10.0`) splatted to `C:\src\xwin-sdk\` and wired via `%USERPROFILE%\.cargo\config.toml` using NDK 29 `clang-cl.exe`, `llvm-lib.exe`, and `rust-lld.exe`.
  - Rust targets: `x86_64-pc-windows-msvc` (host), `aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`.
  - NASM at `C:\src\nasm\nasm-2.16.03`.
- **IMPORTANT PATH rule on Windows**: Keep `C:\Program Files\Git\usr\bin` *after* Windows System32/JDK/Flutter/Cargo on `PATH` so GNU `link.exe` never shadows LLVM/MSVC linking.

## 2. Spaceless NTFS Junction Workaround (`C:\src\ii`)

`immich/mobile`'s `native_toolchain_rust` (`1.0.6`) splits Cargo `.d` depfile paths on ASCII spaces and fails if the workspace path contains a space (such as `immich projecat`).

Create an unprivileged NTFS directory junction if not already present:

```powershell
New-Item -ItemType Junction -Path "C:\src\ii" -Target "c:\Users\abdul\Music\immich projecat\immich-imago"
```

Always run `flutter test`, `flutter build apk`, and Immich Gradle commands inside `C:\src\ii\immich\mobile` (or `C:\src\ii\immich\mobile\android`).

## 3. Code Generation (Already Generated & Checked In)

If you modify Drift tables, Pigeon contracts, Freezed models, or translations in `C:\src\ii\immich\mobile`:

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-21.0.11'
$env:ANDROID_HOME = 'C:\Users\abdul\AppData\Local\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;C:\src\flutter\bin;C:\src\nasm\nasm-2.16.03;$env:USERPROFILE\.cargo\bin;$env:PATH"
cd "C:\src\ii\immich\mobile"

dart run pigeon --input pigeon/imago_editor_api.dart
dart run drift_dev make-migrations
dart run drift_dev schema generate drift_schemas/main/ test/drift/main/generated_migrations/
dart run build_runner build --delete-conflicting-outputs
```

## 4. Release Signing Configuration

Signing credentials are stored outside git in `immich/mobile/android/key.properties` referencing `immich/mobile/android/imago-release.keystore` (RSA 2048, alias `immich-photo-editor`, DN `CN=Immich Photo Editor, OU=Community, O=ImmichImago, L=Local, ST=Local, C=US`). To build a release signed with your own keystore, supply your own `key.properties` or set `ALIAS`, `ANDROID_KEY_PASSWORD`, and `ANDROID_STORE_PASSWORD`.

## 5. Running All Verified Test Suites

### A. IMAGO Standalone Library Tests (JDK 17)

```powershell
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot'
$env:ANDROID_HOME = 'C:\Users\abdul\AppData\Local\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
cd "c:\Users\abdul\Music\immich projecat\immich-imago\imago"
.\gradlew.bat :core:editor-contracts:test :core:render:testDebugUnitTest :editor-embed:testDebugUnitTest --no-daemon
```

### B. Immich Android JVM Tests (JDK 21, via Junction)

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-21.0.11'
$env:ANDROID_HOME = 'C:\Users\abdul\AppData\Local\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;C:\src\flutter\bin;C:\src\nasm\nasm-2.16.03;$env:USERPROFILE\.cargo\bin;$env:PATH"
cd "C:\src\ii\immich\mobile\android"
.\gradlew.bat :app:testDebugUnitTest --no-daemon
```

### C. Immich Flutter Analyzer & Unit/Migration Tests (via Junction)

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-21.0.11'
$env:ANDROID_HOME = 'C:\Users\abdul\AppData\Local\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;C:\src\flutter\bin;C:\src\nasm\nasm-2.16.03;$env:USERPROFILE\.cargo\bin;$env:PATH"
cd "C:\src\ii\immich\mobile"

dart analyze lib/data/db/main/table/asset/imago_recipe.dart lib/infrastructure/repositories/imago_recipe.repository.dart lib/infrastructure/repositories/remote_asset.repository.dart lib/infrastructure/repositories/sync_stream.repository.dart lib/repositories/upload.repository.dart lib/domain/services/imago_editor.service.dart lib/providers/imago_editor.provider.dart lib/providers/app_life_cycle.provider.dart lib/presentation/actions/edit_asset.action.dart lib/providers/infrastructure/platform.provider.dart test/unit/presentation/actions/edit_action_test.dart test/unit/infrastructure/repositories/imago_recipe_repository_test.dart test/unit/domain/services/imago_editor_service_test.dart

flutter test test/unit/presentation/actions/edit_action_test.dart test/drift/main/migration_test.dart test/unit/infrastructure/repositories/imago_recipe_repository_test.dart test/unit/domain/services/imago_editor_service_test.dart
```

## 6. Building & Inspecting the Signed Release APK

```powershell
$env:JAVA_HOME = 'C:\Program Files\Java\jdk-21.0.11'
$env:ANDROID_HOME = 'C:\Users\abdul\AppData\Local\Android\Sdk'
$env:PATH = "$env:JAVA_HOME\bin;C:\src\flutter\bin;C:\src\nasm\nasm-2.16.03;$env:USERPROFILE\.cargo\bin;$env:PATH"
cd "C:\src\ii\immich\mobile"

flutter build apk --release
```

Expected artifact:
- `immich/mobile/build/app/outputs/flutter-apk/app-release.apk` (observed `220,461,625` bytes / `210.2 MB`, SHA-256 `2BCDB8D8C682EE92C2B9CC41B1ACEBC9E44D1C46C79F932A2B1CAE006B2C531D`).

Verify signature and manifest:

```powershell
$apk = "C:\src\ii\immich\mobile\build\app\outputs\flutter-apk\app-release.apk"
& "C:\Users\abdul\AppData\Local\Android\Sdk\build-tools\36.0.0\apksigner.bat" verify --verbose --print-certs $apk
& "C:\Users\abdul\AppData\Local\Android\Sdk\build-tools\36.0.0\aapt2.exe" dump badging $apk
```
