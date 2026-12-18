#!/usr/bin/env bash
#
# Builds NitroNode's C/C++ dependencies (deps/CMakeLists.txt: libuv, tlsuv,
# c-ares, Brotli, zstd, ada, simdutf, ncrypto, BLAKE3, fastpbkdf2) for every
# Android ABI, each ABI into one static libnitronode_deps.a, and zips them:
# build/deps-android/NitroNodeDeps-android.zip, which android/build.gradle
# downloads from this repo's `deps-android-<n>` GitHub release. An app then
# compiles only our own code (cpp/, Nitrogen's), and skips c-ares' CMake
# checks, which took most of the configure step of every ABI.
#
# A new build (a dependency updated, other flags) is a new release
# deps-android-<n>, with nitroNodeDepsRelease and nitroNodeDepsSha256 in
# android/build.gradle.
#
# Usage: scripts/build-deps-android.sh [--install]
#   --install   also extract it into android/nitronode-deps, where the build
#               uses it instead of downloading (to test a build before its
#               release exists)
#
# NDK: $ANDROID_NDK_HOME, or the one React Native 0.84 uses from the SDK.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/deps-android"
OUT="$WORK/NitroNodeDeps-android.zip"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || nproc)"
INSTALL=0
[ "${1:-}" = "--install" ] && INSTALL=1

NDK_VERSION="27.1.12297006"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
NDK="${ANDROID_NDK_HOME:-$SDK/ndk/$NDK_VERSION}"
[ -f "$NDK/build/cmake/android.toolchain.cmake" ] || { echo "No NDK at $NDK (set ANDROID_NDK_HOME)" >&2; exit 1; }
# Below every minSdkVersion we support: a static archive built for an older
# API level links into a newer app, not the reverse.
API=24

# OpenSSL's headers, from the prefab android/build.gradle links (the same
# version: ncrypto and tlsuv are compiled against them)
OPENSSL_AAR_VERSION="3.6.2-3"
OPENSSL_AAR_SHA256="4d9c6a10e2909c0cdbd9cf9af25ef4267c46489f450427941bfa14bb7d07d030"
OPENSSL_AAR_URL="https://repo1.maven.org/maven2/io/github/ronickg/openssl-static/$OPENSSL_AAR_VERSION/openssl-static-$OPENSSL_AAR_VERSION.aar"

ABIS=(arm64-v8a armeabi-v7a x86 x86_64)

arch_of() {
  case "$1" in
    arm64-v8a) echo arm64 ;;
    armeabi-v7a) echo armv7 ;;
    x86) echo x86 ;;
    x86_64) echo x86_64 ;;
  esac
}

rm -rf "$WORK"
mkdir -p "$WORK/stage"

echo "==> OpenSSL headers (openssl-static $OPENSSL_AAR_VERSION)"
curl -sSfL --retry 3 -o "$WORK/openssl.aar" "$OPENSSL_AAR_URL"
echo "$OPENSSL_AAR_SHA256  $WORK/openssl.aar" | shasum -a 256 -c - >/dev/null
unzip -q "$WORK/openssl.aar" 'prefab/modules/crypto/include/*' -d "$WORK/openssl"
OPENSSL_INCLUDE="$WORK/openssl/prefab/modules/crypto/include"

LLVM="$NDK/toolchains/llvm/prebuilt/$(ls "$NDK/toolchains/llvm/prebuilt" | head -1)/bin"
AR="$LLVM/llvm-ar"
STRIP="$LLVM/llvm-strip"

for abi in "${ABIS[@]}"; do
  echo "==> Building $abi"
  build="$WORK/$abi"
  # The flags android/build.gradle gives C++ (RTTI, exceptions), -O2 as its
  # release build, NDEBUG for every configuration.
  cmake -G Ninja -S "$ROOT/deps" -B "$build" \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI="$abi" \
    -DANDROID_PLATFORM="$API" \
    -DANDROID_STL=c++_shared \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="-O2 -DNDEBUG" \
    -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG" \
    -DCMAKE_CXX_FLAGS="-frtti -fexceptions" \
    -DNITRONODE_DEPS_ARCH="$(arch_of "$abi")" \
    -DNITRONODE_DEPS_CARES=ON \
    -DNITRONODE_OPENSSL_INCLUDE="$OPENSSL_INCLUDE" \
    >"$build.configure.log" 2>&1
  cmake --build "$build" -j"$JOBS" >"$build.build.log" 2>&1 || { tail -30 "$build.build.log"; exit 1; }

  # One archive: every static library the build made
  stage="$WORK/stage/$abi"
  mkdir -p "$stage/lib" "$stage/include"
  {
    echo "CREATE $stage/lib/libnitronode_deps.a"
    find "$build" -name '*.a' | sort | sed 's/^/ADDLIB /'
    echo "SAVE"
    echo "END"
  } | "$AR" -M
  # The NDK compiles with -g: without DWARF it is a sixth of the size. Symbols
  # stay, so stack traces still name the functions.
  "$STRIP" --strip-debug "$stage/lib/libnitronode_deps.a"
  # c-ares' generated header, which ares.h includes
  cp "$build/c-ares/ares_build.h" "$stage/include/"
done

# What it was built from, to tell an outdated build
(
  cd "$ROOT"
  echo "ndk $NDK_VERSION, api $API, openssl-static $OPENSSL_AAR_VERSION"
  git submodule status deps 2>/dev/null || true
  git log -1 --format='deps/ at %H' -- deps
) >"$WORK/stage/VERSIONS"

rm -f "$OUT"
(cd "$WORK/stage" && zip -qry "$OUT" .)
SHA256="$(shasum -a 256 "$OUT" | cut -d' ' -f1)"
echo "==> $OUT"
echo "    sha256 $SHA256"

if [ "$INSTALL" = 1 ]; then
  dest="$ROOT/android/nitronode-deps"
  rm -rf "$dest"
  mkdir -p "$dest"
  unzip -q "$OUT" -d "$dest"
  echo "$SHA256" >"$dest/.sha256"
  echo "==> Installed into $dest"
fi
