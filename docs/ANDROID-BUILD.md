# Building for the phone

The toolchain that makes `flutter run` and `flutter build apk` work on this laptop,
why each piece is there, and what breaks when a garbage collection eats it.

## What the build needs

| Piece | Where it comes from | Why |
| --- | --- | --- |
| `aapt2` | `build-tools;36.0.0` | Flutter's Gradle plugin looks for it in the SDK. Without it: `Could not locate aapt` |
| `android.jar` | `platforms;android-36` | The API the app compiles against (`compileSdk`) |
| `adb` | `platform-tools` | `flutter run -d <serial>` |
| licence files | the same SDK | Gradle refuses to *install* a package whose licence it cannot verify |

Flutter reads the SDK from `$ANDROID_SDK_ROOT`, which on this machine is
`~/.cache/android-sdk`. On Android's own tooling that directory would be filled by
`sdkmanager`; here it is filled by **symlinks into the nix store**, so each entry has
to point at something that still exists.

## The one command

```sh
cd ~/projects/Chovos_Hayom
NIXPKGS_ALLOW_UNFREE=1 NIXPKGS_ACCEPT_ANDROID_SDK_LICENSE=1 \
  nix-build --impure tool/android-sdk.nix -o ~/.cache/nix-android-sdk
```

Then point the SDK root's entries at the result:

```sh
S=~/.cache/nix-android-sdk/libexec/android-sdk
cd ~/.cache/android-sdk
ln -sfn "$S/licenses"     licenses
ln -sfn "$S/build-tools"  build-tools
ln -sfn "$S/platforms"    platforms
ln -sfn "$S/platform-tools" platform-tools
```

`-o ~/.cache/nix-android-sdk` is not cosmetic: an unlinked store path is garbage the
next `nix-collect-garbage` takes, and every symlink above then dangles.

Build:

```sh
PATH=$HOME/flutter-3.44.4/bin:$PATH flutter build apk --debug
# → build/app/outputs/flutter-apk/app-debug.apk
```

Run on the device:

```sh
PATH=$HOME/flutter-3.44.4/bin:$PATH flutter run -d ZA2238DZ92
```

## Three traps, each of which cost a run

**`androidenv.androidPkgs.build-tools` is not the narrow thing it looks like.** It
composes the SDK with the emulator and six system images: 19 GB of downloads to get
one `aapt2`. `tool/android-sdk.nix` composes the packages by hand instead —
`composeAndroidPackages { platformVersions = ["36"]; buildToolsVersions = ["36.0.0"];
includeEmulator = false; includeSystemImages = false; }` — which is 452 MB.

**`NIXPKGS_ACCEPT_ANDROID_SDK_LICENSE=1` is Google's SDK agreement, not a nix flag.**
Without it the evaluation stops and prints the whole licence text. It is the same
acceptance `sdkmanager --licenses` performs, done for one command.

**A dangling symlink is worse than a missing one.** Gradle does not say "your
`build-tools` link is broken"; it decides the package is not installed and reports
`Failed to install ... as some licences have not been accepted`, which reads like a
licence problem and is a garbage-collection problem. If that message appears, run
`ls -L ~/.cache/android-sdk/build-tools/36.0.0` first.
