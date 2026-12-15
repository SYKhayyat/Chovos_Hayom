# The Android SDK pieces this project needs, and no others.
#
# `androidenv.androidPkgs.build-tools` looks like the narrow thing to ask for and is
# not: the composed set brings the emulator and six system images with it — 19 GB of
# downloads to get one `aapt2`. This expression composes the SDK by hand instead, so
# the closure is the platform, the build tools, the command-line tools and the
# platform tools, which is under 500 MB.
#
# Build it with:
#
#   NIXPKGS_ALLOW_UNFREE=1 NIXPKGS_ACCEPT_ANDROID_SDK_LICENSE=1 \
#     nix-build --impure tool/android-sdk.nix -o ~/.cache/nix-android-sdk
#
# `NIXPKGS_ALLOW_UNFREE=1` is because the SDK itself is unfree; the licence variable
# is Google's SDK agreement, which is accepted by whoever runs the command. Both are
# documented in docs/ANDROID-BUILD.md, with the symlink step that points Flutter's
# `ANDROID_SDK_ROOT` at the result.
with import <nixpkgs> {};
(androidenv.composeAndroidPackages {
  platformVersions = [ "36" ];
  buildToolsVersions = [ "36.0.0" ];
  includeEmulator = false;
  includeSystemImages = false;
  includeSources = false;
  includeNDK = false;
}).androidsdk
