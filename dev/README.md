# Building Ports of Call for macOS, Windows and Android

These instructions are for developers. Players can use the [ready-to-run Universal app](../README.md#getting-started). Run these commands from the repository root on a Mac. Use a recent Xcode with the macOS 26 SDK or newer, the Metal compiler, support for both arm64 and x86_64, and Python 3.10 or later. The macOS deployment target is 11.0. The game selects Metal 4 on supported systems and uses the compatibility renderer elsewhere.

## Local build

```sh
xcrun -sdk macosx -find metal
python3 -m venv .venv
.venv/bin/python -m pip install -r dev/requirements.txt
.venv/bin/python dev/build.py "$HOME/Downloads/PortsOfCall.adf"
open "dev/build/Ports of Call.app"
```

For compilation, use the English reference disk matching the hashes below. You can also pass a directory containing the extracted game with its original filenames and `fonts/rdk1/` hierarchy. For a disk image, the importer expects an uncompressed 880 KiB Amiga OFS ADF. It never mounts the disk. It checks the SHA-256 of each required file against [the supported file list](amiga.py), so differences in unused sectors or personal saves on the disk do not affect the import.

The supported `PortsOfCall` executable is 177,784 bytes with SHA-256 `8ad78c1fa495bcb35f70d322eccaf59163e0294a885f32ecabb4b1238622f4f3`. If you see a mismatch, check the edition, language and disk format. Builds use the original addressing layout of this specific executable.

## Release wrapper

The wrapper embeds the native disk importer, the illustrated guide and the media manifest. It reads a local ADF during compilation to produce the native executable. At first launch the user supplies an ADF, a ZIP containing the ADF or the extracted folder. The wrapper validates each file, relocates the program locally and stores the game data directly in `~/Library/Application Support/Ports of Call/`. When upgrading, it validates and copies the files from the previous version-specific subfolder. It only replaces individual game files, preserving `Games/` and other content. It supports stored and deflated entries in ordinary ZIP archives.

```sh
.venv/bin/python dev/build.py "$HOME/Downloads/PortsOfCall.adf" --wrapper
MTL_HUD_ENABLED=1 .venv/bin/python dev/smoke.py --wrapper "$HOME/Downloads/PortsOfCall.adf"
```

Package only `dev/build/wrapper/Ports of Call.app` for distribution. The full local build and generated game files are private. The wrapper test runs a fresh ZIP import with multiple ADFs, an offline restart and a fresh ADF import using separate temporary game data directories. It also checks migration from the old layout and preservation of an existing save.

### Additional disk editions

For a wrapper with the extended importer, pass one local ADF or single-disk ZIP per additional file set. The supported 1.0 editions are English (`PortsOfCall`), English (`PoC`), Spanish and German (`PortsOfCallG`). The 1989 English 1.1 disk from The Disc Company differs from the base edition only in `filer.dat`. Pass it as an additional import source alongside the 1.0 disks. The developer needs the reference files to generate the conversion tables. Each player supplies just one supported disk.

```sh
.venv/bin/python dev/build.py "$HOME/Downloads/PortsOfCall.adf" --wrapper \
  --import-sources "$HOME/Disks/english.zip" "$HOME/Disks/short-name.zip" \
  "$HOME/Disks/spanish.zip" "$HOME/Disks/PORTSOFCALL.ADF" \
  "$HOME/Disks/Ports_of_Call_v1.1_1989_Disc_Company_The.adf"
```

[editions.py](editions.py) checks complete file sets and generates compressed differences in the ignored build directory. The wrapper checks every input digest before conversion and verifies the resulting files and relocated memory against the reference build. It never runs the disk's boot code. Without additional references, a clean build accepts only the base edition.

Pass the same `--import-sources` arguments to `dev/smoke.py --wrapper "$HOME/Downloads/PortsOfCall.adf"` to test each disk in a fresh profile. Add `--app "/path/to/Ports of Call.app"` to test an unpacked distribution copy. The test compares all nine installed files with the reference and checks that an existing save survives each import.

## Offline manual

The build combines [14 translated chapters](guide/chapters.json), [ten German scans](guide/scans/), three screenshots per language and the [reader template](guide/reader.html) into `Contents/Resources/Manual/index.html`. English figures reuse the files in [screenshots](../screenshots/). The other languages use the matching directories in `dev/guide/`. The reader uses the language order and interface strings from `Translations.inc`.

The wrapper smoke test checks the packaged chapters, language count, screenshots and scans before importing a disk.

## Optional local resources

The private build uses the disk's own fonts, sound effects and Classic picture set. Both builds include the full offline manual in all nine launcher languages. The launchers fetch the shared graphics and music on first use. Some embedded artwork in Classic retains its English labels.

If you have the full Mac edition, you can import its additional resources during the build.

```sh
.venv/bin/python dev/build.py "$HOME/Downloads/PortsOfCall.adf" \
  --extras "/Applications/Ports of Call.app/Contents/Resources"
```

Use a trusted local folder. The importer looks only for the following files. All are optional.

- `pictures-de.dat` for the additional German Classic artwork.
- `topaz8-header.bin`, `topaz8-locations.bin` and `topaz8-strike.bin` as a set for the system font.
- `Manual/index.html` to override the built-in manual with a custom offline reader.

## How it works

1. [amiga.py](amiga.py) validates disk blocks and the game files. [inspect68.py](inspect68.py) reads and relocates the Amiga executable.
2. [translate.py](translate.py) uses Capstone to translate reachable 68000 instructions into C. [universal.py](universal.py) builds both architectures and combines them with `lipo`.
3. [App.m](App.m) provides the launcher, menus and WebKit reader. [Display.m](Display.m) presents the Classic or [HD](HDView.m) frame with Metal. [Localization.m](Localization.m) maps text into the selected language. [Autosave.m](Autosave.m) stores the last valid checkpoint.
4. [build.py](build.py) compiles both shaders, packages the native app, signs it locally and verifies its signature. The private build tree contains the original data, generated source and executable. Keep `dev/build/` out of source control. Store your original disk and any optional inputs outside the checkout.

## Verification

Run the tests from a graphical session with a Metal device.

```sh
MTL_HUD_ENABLED=1 .venv/bin/python dev/smoke.py
```

The test checks the signature and both CPU slices, then runs the native slice for 610 frames per run. It covers the default renderer, the compatibility renderer and English Classic mode. Smoke runs use a temporary save directory.

## Shared media

All three launchers use `dev/media.txt`. Its first line pins the archive URL to a Git commit. The next line contains the archive SHA-256, followed by a digest, byte count and relative path per file. The native Mac smoke test can use the local copy of `work.zip`.

To change the media, run `python3 dev/pack_media.py` from the repository root with ImageMagick, jpegtran and the Xcode tools installed. Commit the new root archive first, then replace the branch name in the first manifest line with that commit ID. Verify a clean download before distributing any new app. Keep the uncompressed source artwork and tracks outside the app resources.

## Building the other launchers on macOS

Build the macOS wrapper first. This generates the translated pages, import tables and offline manual used by both targets. Run these commands from the repository root.

### Windows x64

Install MinGW-w64 and use a CrossOver bottle named `IDE` with the .NET Framework 4.8 compiler. Run `bash dev/windows/build.sh`. The distributable ZIP is `dev/build/win64/Ports-of-Call-Windows-x64.zip`. Only distribute this ZIP. The build directory may contain local test profiles.

### Android

The minimum is Android 10 (API 29). Gradle passes the same minimum API to the native compiler for both ABIs. Use Android Studio, SDK 36, NDK 28.2.13676358 and a JDK compatible with Gradle 9.4.1. Set `ANDROID_HOME` if the SDK is outside `~/Library/Android/sdk`.

```sh
python3 -B dev/portable/prepare.py
cd dev/android
./gradlew assembleDebug
```

Open `dev/android` in Android Studio after preparation. Gradle builds the ARM64 and x86-64 shared libraries and packages the four shared resource files. The test APK in `dev/android/build/outputs/apk/debug/` uses Android's local debug signing key. For distribution, run `./gradlew assembleRelease` and sign the resulting unsigned APK using the project’s release certificate. Verify it with `apksigner verify`. Keep all signing keys outside the repository.

### Rendering

The shared C backend in `portable/hd.h` reads the live scene and emits drawing commands in game coordinates. `windows/Hd.cs` and `android/src/main/java/de/slsoft/portsofcall/Hd.java` render at the window or device resolution. `portable/prepare.py` extracts map registrations, routes, harbour props and obstacle relief code from the Mac implementation. Regenerate after edits to `HDView.m` or `SeaHazards.h`.
