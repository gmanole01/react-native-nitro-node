project(NitroNode)
cmake_minimum_required(VERSION 3.9.0)

set(PACKAGE_NAME NitroNode)
set(CMAKE_VERBOSE_MAKEFILE ON)
set(CMAKE_CXX_STANDARD 20)

# Enable Raw Props parsing in react-native (for Nitro Views)
add_compile_options(-DRN_SERIALIZABLE_STATE=1)

# OpenSSL, from the openssl-static prefab (see build.gradle)
find_package(opensslstatic REQUIRED CONFIG)

# Our C/C++ dependencies (deps/CMakeLists.txt: libuv, tlsuv, c-ares, Brotli,
# zstd, ada, simdutf, ncrypto, BLAKE3, fastpbkdf2). Prebuilt by default:
# NITRONODE_DEPS_DIR is the libnitronode_deps.a of every ABI that
# build.gradle downloads (scripts/build-deps-android.sh), so only our own code
# compiles here. Without it (nitroNodeDepsFromSource=true) they are built from
# deps/, as the prebuilt is.
if(NITRONODE_DEPS_DIR)
        add_library(nitronode_deps STATIC IMPORTED)
        set_target_properties(nitronode_deps PROPERTIES
                IMPORTED_LOCATION "${NITRONODE_DEPS_DIR}/${CMAKE_ANDROID_ARCH_ABI}/lib/libnitronode_deps.a")
        # c-ares' generated ares_build.h
        target_include_directories(nitronode_deps INTERFACE "${NITRONODE_DEPS_DIR}/${CMAKE_ANDROID_ARCH_ABI}/include")
else()
        if(CMAKE_ANDROID_ARCH_ABI STREQUAL "arm64-v8a")
                set(NITRONODE_DEPS_ARCH arm64)
        elseif(CMAKE_ANDROID_ARCH_ABI STREQUAL "armeabi-v7a")
                set(NITRONODE_DEPS_ARCH armv7)
        else()
                set(NITRONODE_DEPS_ARCH ${CMAKE_ANDROID_ARCH_ABI})
        endif()
        set(NITRONODE_DEPS_CARES ON)
        add_subdirectory(../deps ${CMAKE_BINARY_DIR}/nitronode_deps_build)
endif()

add_library(${PACKAGE_NAME} SHARED
        src/main/cpp/cpp-adapter.cpp
        ../cpp/core/UVLoop.cpp
        ../cpp/dgram/HybridDgram.cpp
        ../cpp/dgram/HybridDgramSocket.cpp
        ../cpp/dns/HybridDns.cpp
        ../cpp/fs/HybridFs.cpp
        ../cpp/net/HybridNet.cpp
        ../cpp/net/HybridNetServer.cpp
        ../cpp/net/HybridNetSocket.cpp
        ../cpp/net/SockAddrUtil.cpp
        ../cpp/tls/HybridTls.cpp
        ../cpp/tls/HybridTlsSocket.cpp
        ../cpp/tls/HybridTlsServer.cpp
        ../cpp/tls/HybridTlsSecureContext.cpp
        ../cpp/timers/HybridTimers.cpp
        ../cpp/zlib/HybridZlib.cpp
        ../cpp/zlib/CompressionContexts.cpp
        ../cpp/url/HybridUrl.cpp

        # crypto
        ../cpp/crypto/argon2/HybridArgon2.cpp
        ../cpp/crypto/blake3/HybridBlake3.cpp
        ../cpp/crypto/certificate/HybridCertificate.cpp
        ../cpp/crypto/cipher/CCMCipher.cpp
        ../cpp/crypto/cipher/GCMCipher.cpp
        ../cpp/crypto/cipher/HybridCipher.cpp
        ../cpp/crypto/cipher/HybridRsaCipher.cpp
        ../cpp/crypto/cipher/OCBCipher.cpp
        ../cpp/crypto/cipher/XSalsa20Cipher.cpp
        ../cpp/crypto/cipher/XSalsa20Poly1305Cipher.cpp
        ../cpp/crypto/cipher/XChaCha20Poly1305Cipher.cpp
        ../cpp/crypto/cipher/ChaCha20Cipher.cpp
        ../cpp/crypto/cipher/ChaCha20Poly1305Cipher.cpp
        ../cpp/crypto/dh/HybridDiffieHellman.cpp
        ../cpp/crypto/dh/HybridDhKeyPair.cpp
        ../cpp/crypto/dsa/HybridDsaKeyPair.cpp
        ../cpp/crypto/ec/HybridEcKeyPair.cpp
        ../cpp/crypto/ecdh/HybridECDH.cpp
        ../cpp/crypto/ed25519/HybridEdKeyPair.cpp
        ../cpp/crypto/hash/HybridHash.cpp
        ../cpp/crypto/hmac/HybridHmac.cpp
        ../cpp/crypto/hkdf/HybridHkdf.cpp
        ../cpp/crypto/kmac/HybridKmac.cpp
        ../cpp/crypto/keys/HybridKeyObjectHandle.cpp
        ../cpp/crypto/keys/KeyObjectData.cpp
        ../cpp/crypto/mldsa/HybridMlDsaKeyPair.cpp
        ../cpp/crypto/mlkem/HybridMlKemKeyPair.cpp
        ../cpp/crypto/slhdsa/HybridSlhDsaKeyPair.cpp
        ../cpp/crypto/pbkdf2/HybridPbkdf2.cpp
        ../cpp/crypto/prime/HybridPrime.cpp
        ../cpp/crypto/random/HybridRandom.cpp
        ../cpp/crypto/rsa/HybridRsaKeyPair.cpp
        ../cpp/crypto/scrypt/HybridScrypt.cpp
        ../cpp/crypto/sign/HybridSignHandle.cpp
        ../cpp/crypto/sign/HybridVerifyHandle.cpp
        ../cpp/crypto/turboshake/HybridTurboShake.cpp
        ../cpp/crypto/x509/HybridX509Certificate.cpp
        ../cpp/crypto/utils/HybridUtils.cpp
        ../cpp/crypto/utils/QuickCryptoUtils.cpp
)

# Add Nitrogen specs :)
include(${CMAKE_SOURCE_DIR}/../nitrogen/generated/android/NitroNode+autolinking.cmake)

# Set up local includes
include_directories(
        "src/main/cpp"
        "../cpp"
        "../cpp/core"
        "../cpp/net"
        "../cpp/dgram"
        "../cpp/dns"
        "../cpp/fs"
        "../cpp/tls"
        "../cpp/timers"
        "../cpp/zlib"
        "../cpp/url"
        "../deps/ada"

        # crypto
        "../cpp/crypto/argon2"
        "../cpp/crypto/blake3"
        "../cpp/crypto/certificate"
        "../cpp/crypto/cipher"
        "../cpp/crypto/dh"
        "../cpp/crypto/dsa"
        "../cpp/crypto/ec"
        "../cpp/crypto/ecdh"
        "../cpp/crypto/ed25519"
        "../cpp/crypto/hash"
        "../cpp/crypto/hkdf"
        "../cpp/crypto/hmac"
        "../cpp/crypto/kmac"
        "../cpp/crypto/keys"
        "../cpp/crypto/mldsa"
        "../cpp/crypto/mlkem"
        "../cpp/crypto/slhdsa"
        "../cpp/crypto/pbkdf2"
        "../cpp/crypto/prime"
        "../cpp/crypto/random"
        "../cpp/crypto/rsa"
        "../cpp/crypto/sign"
        "../cpp/crypto/scrypt"
        "../cpp/crypto/turboshake"
        "../cpp/crypto/utils"
        "../cpp/crypto/x509"

        # crypto deps
        "../deps/blake3/c"
        "../deps/fastpbkdf2"
        "../deps/ncrypto/include"
        "../deps/simdutf/include"
)

target_include_directories(${PACKAGE_NAME} PRIVATE
        ../deps/libuv/include
        ../deps/c-ares/include
        ../deps/tlsuv/include
        ../deps/brotli/c/include
        ../deps/zstd/lib
)

find_library(LOG_LIB log)

# Link all libraries together
target_link_libraries(
        ${PACKAGE_NAME}
        ${LOG_LIB}
        android
        z # <-- the system zlib, for zlib
        nitronode_deps # <-- libuv, tlsuv, c-ares, Brotli, zstd, ada, simdutf, ncrypto, BLAKE3, fastpbkdf2
        opensslstatic::ssl # <-- OpenSSL   (SSL)
        opensslstatic::crypto # <-- OpenSSL   (Crypto)
)

# Keep every symbol we pull in from a static archive — all of OpenSSL and our deps — out
# of this .so's dynamic symbol table, so our OpenSSL and another library's
# OpenSSL cannot interpose on each other at runtime. Symbols from our own
# sources are unaffected, so the Nitro/JNI entry points stay exported.
# See issue #1059.
target_link_options(${PACKAGE_NAME} PRIVATE "-Wl,--exclude-libs,ALL")

if(SODIUM_ENABLED)
        add_definitions(-DBLSALLOC_SODIUM)
        find_package(sodium REQUIRED CONFIG)
        target_link_libraries(
                ${PACKAGE_NAME}
                sodium::sodium
        )
endif()