# The C/C++ dependencies of NitroNode, without our own code (cpp/) or
# anything that needs React Native, JSI or NitroModules: libuv, tlsuv, c-ares
# (Android), Brotli, zstd, ada, simdutf, ncrypto, BLAKE3 and fastpbkdf2, each
# a static library.
#
# Built two ways:
#   - by scripts/build-deps-android.sh and scripts/build-deps-apple.sh into
#     the prebuilt libnitronode_deps.a that android/CMakeLists.txt and
#     NitroNode.podspec download (an app then compiles only our code);
#   - from source, by android/CMakeLists.txt (add_subdirectory) when the app
#     sets nitroNodeDepsFromSource=true.
#
# Inputs:
#   NITRONODE_DEPS_ARCH         arm64, armv7, x86 or x86_64 (BLAKE3's SIMD)
#   NITRONODE_OPENSSL_INCLUDE   OpenSSL's headers, unless the targets
#                               opensslstatic::ssl/crypto already exist (the
#                               prefab, when android/CMakeLists.txt builds us)
#   NITRONODE_DEPS_CARES        ON to build c-ares too (Android; on Apple
#                               platforms it is ios/Frameworks/c-ares.xcframework)
cmake_minimum_required(VERSION 3.22)
project(NitroNodeDeps C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

option(NITRONODE_DEPS_CARES "build c-ares" OFF)
set(NITRONODE_DEPS_ARCH "" CACHE STRING "arm64, armv7, x86 or x86_64")
set(NITRONODE_OPENSSL_INCLUDE "" CACHE PATH "OpenSSL's include directory")

# OpenSSL: only its headers. The deps are static libraries, so OpenSSL itself
# is linked by NitroNode (the prefab on Android, NitroNodeOpenSSL.xcframework
# on Apple platforms). tlsuv's patched src/openssl/CMakeLists.txt asks for
# these targets.
foreach(lib ssl crypto)
  if(NOT TARGET opensslstatic::${lib})
    if(NOT NITRONODE_OPENSSL_INCLUDE)
      message(FATAL_ERROR "NITRONODE_OPENSSL_INCLUDE is not set")
    endif()
    add_library(opensslstatic::${lib} INTERFACE IMPORTED GLOBAL)
    target_include_directories(opensslstatic::${lib} INTERFACE "${NITRONODE_OPENSSL_INCLUDE}")
  endif()
endforeach()

# libuv: the static library only
set(LIBUV_BUILD_SHARED OFF CACHE BOOL "" FORCE)
set(LIBUV_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LIBUV_BUILD_BENCH OFF CACHE BOOL "" FORCE)
add_subdirectory(libuv)
# tlsuv looks for this target first. Without it, it asks pkg-config for a
# system libuv: missing on most machines, and the host's (e.g. Homebrew's)
# headers where there is one.
add_library(libuv::uv ALIAS uv_a)

# tlsuv: its TLS engine on OpenSSL, no HTTP client
set(TLSUV_HTTP OFF CACHE BOOL "" FORCE)
set(TLSUV_TLSLIB "openssl" CACHE STRING "" FORCE)
add_subdirectory(tlsuv)

if(NITRONODE_DEPS_CARES)
  set(CARES_STATIC ON CACHE BOOL "" FORCE)
  set(CARES_STATIC_PIC ON CACHE BOOL "" FORCE)
  set(CARES_SHARED OFF CACHE BOOL "" FORCE)
  set(CARES_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
  set(CARES_BUILD_TESTS OFF CACHE BOOL "" FORCE)
  set(CARES_INSTALL OFF CACHE BOOL "" FORCE)
  add_subdirectory(c-ares)
endif()

# Brotli and zstd, for zlib: only their .c files
file(GLOB BROTLI_SOURCES
  "brotli/c/common/*.c"
  "brotli/c/dec/*.c"
  "brotli/c/enc/*.c")
add_library(nitro_brotli STATIC ${BROTLI_SOURCES})
target_include_directories(nitro_brotli PUBLIC "brotli/c/include")

file(GLOB ZSTD_SOURCES
  "zstd/lib/common/*.c"
  "zstd/lib/compress/*.c"
  "zstd/lib/decompress/*.c")
add_library(nitro_zstd STATIC ${ZSTD_SOURCES})
target_include_directories(nitro_zstd PUBLIC "zstd/lib")
# no x86 assembly, no legacy formats; multithreading (ZSTD_c_nbWorkers), as Node
target_compile_definitions(nitro_zstd PRIVATE ZSTD_DISABLE_ASM=1 ZSTD_LEGACY_SUPPORT=0 ZSTD_MULTITHREAD=1)

# url: ada, the WHATWG URL parser Node uses
add_library(nitro_ada STATIC ada/ada.cpp)
target_include_directories(nitro_ada PUBLIC ada)

# crypto: simdutf, ncrypto, BLAKE3 (its C implementation) and fastpbkdf2
add_library(nitro_simdutf STATIC simdutf/src/simdutf.cpp)
target_include_directories(nitro_simdutf PUBLIC simdutf/include PRIVATE simdutf/src)

add_library(nitro_ncrypto STATIC
  ncrypto/src/aead.cpp
  ncrypto/src/engine.cpp
  ncrypto/src/ncrypto.cpp)
target_include_directories(nitro_ncrypto PUBLIC ncrypto/include)
target_link_libraries(nitro_ncrypto PRIVATE opensslstatic::crypto opensslstatic::ssl)

# BLAKE3: NEON on arm64. Its x86 SIMD needs assembly we don't build, and
# 32-bit ARM uses the portable code.
set(BLAKE3_SOURCES blake3/c/blake3.c blake3/c/blake3_dispatch.c blake3/c/blake3_portable.c)
if(NITRONODE_DEPS_ARCH STREQUAL "arm64")
  list(APPEND BLAKE3_SOURCES blake3/c/blake3_neon.c)
endif()
add_library(nitro_blake3 STATIC ${BLAKE3_SOURCES})
target_include_directories(nitro_blake3 PUBLIC blake3/c)
if(NITRONODE_DEPS_ARCH MATCHES "^x86")
  target_compile_definitions(nitro_blake3 PRIVATE BLAKE3_NO_SSE2 BLAKE3_NO_SSE41 BLAKE3_NO_AVX2 BLAKE3_NO_AVX512)
endif()

add_library(nitro_fastpbkdf2 STATIC fastpbkdf2/fastpbkdf2.c)
target_include_directories(nitro_fastpbkdf2 PUBLIC fastpbkdf2)
target_link_libraries(nitro_fastpbkdf2 PRIVATE opensslstatic::crypto)

# Everything above, for android/CMakeLists.txt's from-source build
add_library(nitronode_deps INTERFACE)
target_link_libraries(nitronode_deps INTERFACE
  tlsuv uv_a nitro_brotli nitro_zstd nitro_ada nitro_simdutf nitro_ncrypto nitro_blake3 nitro_fastpbkdf2)
if(NITRONODE_DEPS_CARES)
  target_link_libraries(nitronode_deps INTERFACE c-ares::cares)
endif()
