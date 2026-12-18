#!/usr/bin/env bash
#
# Builds NitroNode's C/C++ dependencies (deps/CMakeLists.txt: libuv, tlsuv,
# Brotli, zstd, ada, simdutf, ncrypto, BLAKE3, fastpbkdf2; c-ares has its own
# xcframework, scripts/build-cares-apple.sh) for every Apple platform
# NitroNode supports, into NitroNodeDeps.xcframework (one static
# libnitronode_deps.a per slice), zipped as
# build/deps-apple/NitroNodeDeps-apple.zip, which NitroNode.podspec downloads
# from this repo's `deps-apple-<n>` GitHub release. An app then compiles only
# our own code (cpp/, Nitrogen's).
#
# Every file is compiled with our OpenSSL's prefix header, as the pod's own
# are: tlsuv, ncrypto and fastpbkdf2 call OpenSSL by its renamed rnnn_*
# symbols. That OpenSSL is ios/openssl (downloaded by `pod install`, or here
# from the release NitroNode.podspec names).
#
# Every global symbol is renamed to rnnn_* (scripts/apple-symbol-prefix.sh:
# C at link level, the C++ namespaces by macro), so another library in the
# app with its own libuv, zstd, ncrypto... can't clash with ours. The zip
# holds nitronode_deps_prefix.h, which the pod force-includes to call them.
#
# A new build (a dependency updated, other flags) is a new release
# deps-apple-<n>, with deps_release and deps_sha256 in NitroNode.podspec.
#
# Usage: scripts/build-deps-apple.sh [--install]   (yarn build:deps:ios)
#   --install   also extract it into ios/nitronode-deps, where `pod install`
#               uses it instead of downloading (to test a build before its
#               release exists)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/deps-apple"
OUT="$WORK/NitroNodeDeps-apple.zip"
JOBS="$(sysctl -n hw.ncpu)"
# shellcheck source=apple-symbol-prefix.sh
source "$ROOT/scripts/apple-symbol-prefix.sh"
INSTALL=0
[ "${1:-}" = "--install" ] && INSTALL=1

# The platforms in NitroNode.podspec, as c-ares' and OpenSSL's. Deployment
# targets are at or below ours: a static archive built for an older minimum
# links into a newer app, not the reverse.
#
# variant | sdk | CMAKE_SYSTEM_NAME | ld platform_version | archs | target triple suffix
SLICES=(
  "ios-arm64|iphoneos|iOS|ios|arm64|apple-ios13.0"
  "ios-arm64_x86_64-simulator|iphonesimulator|iOS|ios-simulator|arm64 x86_64|apple-ios13.0-simulator"
  "macos-arm64_x86_64|macosx|Darwin|macos|arm64 x86_64|apple-macos11.0"
  "xros-arm64|xros|visionOS|xros|arm64|apple-xros1.0"
  "xros-arm64_x86_64-simulator|xrsimulator|visionOS|xros-simulator|arm64 x86_64|apple-xros1.0-simulator"
)

# Our OpenSSL: the one NitroNode.podspec names
OPENSSL_DIR="$ROOT/ios/openssl"
podspec_value() { sed -n "s/^ *$1 = \"\(.*\)\"$/\1/p" "$ROOT/NitroNode.podspec" | head -1; }
OPENSSL_VERSION="$(podspec_value openssl_version)"
OPENSSL_SHA256="$(podspec_value openssl_sha256)"
OPENSSL_RELEASE="openssl-apple-$OPENSSL_VERSION-$(sed -n 's/^ *openssl_release = "openssl-apple-#{openssl_version}-\(.*\)"$/\1/p' "$ROOT/NitroNode.podspec")"
if [ "$(cat "$OPENSSL_DIR/.sha256" 2>/dev/null)" != "$OPENSSL_SHA256" ]; then
  echo "==> Downloading OpenSSL $OPENSSL_VERSION ($OPENSSL_RELEASE)"
  mkdir -p "$WORK"
  archive="$WORK/NitroNodeOpenSSL.zip"
  curl -sSfL --retry 3 -o "$archive" \
    "https://github.com/gmanole01/react-native-nitro-node/releases/download/$OPENSSL_RELEASE/NitroNodeOpenSSL-$OPENSSL_VERSION.zip"
  echo "$OPENSSL_SHA256  $archive" | shasum -a 256 -c - >/dev/null
  rm -rf "$OPENSSL_DIR"
  unzip -q "$archive" -d "$OPENSSL_DIR"
  echo "$OPENSSL_SHA256" >"$OPENSSL_DIR/.sha256"
  rm "$archive"
fi

# Builds libnitronode_deps.a for one arch of one slice, its symbols renamed.
build_arch() {
  local sdk="$1" system="$2" platform="$3" arch="$4" triple_suffix="$5" out="$6"
  local sysroot flags min
  sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
  flags="-target $arch-$triple_suffix -include $OPENSSL_DIR/nitronode_openssl_prefix.h$NAMESPACE_FLAGS"
  min="${triple_suffix##*-apple-}"
  min="$(echo "${min%-simulator}" | tr -dc '0-9.')"

  rm -rf "$out"
  mkdir -p "$out"
  # The target triple, not CMAKE_OSX_ARCHITECTURES/DEPLOYMENT_TARGET: it
  # also picks the simulator. -O2 and NDEBUG, as Android's prebuilt.
  cmake -S "$ROOT/deps" -B "$out/build" \
    -DCMAKE_SYSTEM_NAME="$system" \
    -DCMAKE_OSX_SYSROOT="$sysroot" \
    -DCMAKE_OSX_ARCHITECTURES="" \
    -DCMAKE_C_COMPILER="$(xcrun --sdk "$sdk" -f clang)" \
    -DCMAKE_CXX_COMPILER="$(xcrun --sdk "$sdk" -f clang++)" \
    -DCMAKE_C_FLAGS="$flags" \
    -DCMAKE_CXX_FLAGS="$flags" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="-O2 -DNDEBUG" \
    -DCMAKE_CXX_FLAGS_RELEASE="-O2 -DNDEBUG" \
    -DNITRONODE_DEPS_ARCH="$arch" \
    -DNITRONODE_OPENSSL_INCLUDE="$OPENSSL_DIR/include" \
    >"$out/configure.log" 2>&1 || { tail -30 "$out/configure.log"; exit 1; }
  cmake --build "$out/build" -j"$JOBS" >"$out/build.log" 2>&1 || { tail -30 "$out/build.log"; exit 1; }

  # One archive: every static library the build made, renamed
  find "$out/build" -name '*.a' | sort >"$out/archives.txt"
  # shellcheck disable=SC2046
  prefix_archive "$out/libnitronode_deps.a" "$arch" "$platform" "$sdk" "$min" $(cat "$out/archives.txt") \
    2>"$out/prefix.log" || { tail -30 "$out/prefix.log"; exit 1; }
  check_prefixed "$out/libnitronode_deps.a" "$arch"
  cat "$out/libnitronode_deps.a.symbols" >>"$WORK/all-symbols.txt"
}

rm -rf "$WORK/slices" "$WORK/stage" "$OUT" "$WORK/all-symbols.txt"
mkdir -p "$WORK/slices" "$WORK/stage"
create_args=()

for slice in "${SLICES[@]}"; do
  IFS='|' read -r variant sdk system platform archs triple_suffix <<<"$slice"
  echo "==> Building $variant"
  arch_libs=()
  for arch in $archs; do
    out="$WORK/slices/$variant/$arch"
    build_arch "$sdk" "$system" "$platform" "$arch" "$triple_suffix" "$out"
    arch_libs+=("$out/libnitronode_deps.a")
  done

  mkdir -p "$WORK/slices/$variant/lib"
  xcrun lipo -create "${arch_libs[@]}" -output "$WORK/slices/$variant/lib/libnitronode_deps.a"
  create_args+=(-library "$WORK/slices/$variant/lib/libnitronode_deps.a")
done

xcrun xcodebuild -create-xcframework "${create_args[@]}" -output "$WORK/stage/NitroNodeDeps.xcframework" >/dev/null

# The header the pod force-includes, after OpenSSL's: the C symbols of the
# public headers our code includes, then the namespaces, as they were built.
D="$ROOT/deps"
write_prefix_header "$WORK/stage/nitronode_deps_prefix.h" scripts/build-deps-apple.sh "$WORK/all-symbols.txt" \
  -target arm64-apple-ios13.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
  -include "$OPENSSL_DIR/nitronode_openssl_prefix.h" -I"$OPENSSL_DIR/include" \
  -DZSTD_STATIC_LINKING_ONLY=1 -DTLS_IMPL=openssl -DUSE_OPENSSL \
  -I"$D/libuv/include" -I"$D/tlsuv/include" -I"$D/brotli/c/include" -I"$D/zstd/lib" \
  -I"$D/blake3/c" -I"$D/fastpbkdf2" \
  -- uv.h tlsuv/tls_engine.h tlsuv/tlsuv.h brotli/encode.h brotli/decode.h zstd.h zstd_errors.h blake3.h fastpbkdf2.h
for ns in "${PREFIXED_NAMESPACES[@]}"; do
  echo "#define $ns $SYMBOL_PREFIX$ns"
done >>"$WORK/stage/nitronode_deps_prefix.h"

# What it was built from, to tell an outdated build
(
  cd "$ROOT"
  echo "$(xcodebuild -version | head -1), openssl $OPENSSL_RELEASE"
  git submodule status deps 2>/dev/null || true
  git log -1 --format='deps/ at %H' -- deps
) >"$WORK/stage/VERSIONS"

(cd "$WORK/stage" && zip -qry "$OUT" .)
SHA256="$(shasum -a 256 "$OUT" | cut -d' ' -f1)"
echo "==> $OUT"
echo "    sha256 $SHA256"

if [ "$INSTALL" = 1 ]; then
  dest="$ROOT/ios/nitronode-deps"
  rm -rf "$dest"
  mkdir -p "$dest"
  unzip -q "$OUT" -d "$dest"
  echo "$SHA256" >"$dest/.sha256"
  echo "==> Installed into $dest"
fi
