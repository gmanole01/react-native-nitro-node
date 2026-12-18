# react-native-nitro-node

Node.js core modules (`fs`, `net`, `dgram`, `tls`, `dns` (and `dns/promises`), `http`, `https`, `crypto`,
`timers` (and `timers/promises`), `stream` (and `stream/promises`), `zlib`, `url`, `util` (in part), `process`, `buffer`, `events`, `stream`, `os`, `path`, `querystring`,
`punycode`, `assert`, and `http2` as stubs) for React Native, built on **libuv** through **Nitro Modules** (nitrogen 0.35.x).
Goal: packages written for Node work unchanged in a React Native app, and keep
working while the app is in the background. Platforms: iOS, Android,
macOS through react-native-macos (the same pod as iOS), and Windows through
react-native-windows (experimental: builds, the example runs on ARM64). Author: George Manole.

README.md is the user-facing documentation (usage, the compatibility tables,
How it works, Roadmap). Read it for what is implemented; keep it up to date
when adding or changing an API.

## Layout

- `src/native/specs/node.nitro.ts`: the Nitro specs (HybridObject interfaces
  and structs). After changing it run `npx nitrogen`, which regenerates
  `nitrogen/generated/` (never edit that by hand). New native files must also
  be added to `android/CMakeLists.txt` (sources and include dirs) and
  `NitroNode.podspec` (header paths) and `windows/NitroNode/NitroNode.vcxproj`
  (include dirs; its sources are globs), and new HybridObjects to `nitro.json`
  autolinking. Nitrogen adding files means `pod install` / a Gradle sync.
- `src/native/index.ts`: creates the HybridObjects and exports them to the TS
  modules.
- `src/<module>/<module>.ts` + `index.ts`: one folder per Node module, each a
  `package.json` export (`react-native-nitro-node/<module>`). A sub-module has a
  folder inside its module's: `src/timers/promises/` for `timers/promises`.
- `src/http2/`: stubs only, the base classes (sessions, streams, servers,
  `Http2ServerRequest`/`Response`) and the common functions (`connect`,
  `createServer`, `createSecureServer`, `getDefaultSettings`, `constants`).
  The user removed `getPackedSettings`/`getUnpackedSettings`; don't add them back.
- `src/polyfill/index.ts`: `react-native-nitro-node/polyfill`, a side-effect
  import (first in the app's entry file) that sets `global.Buffer` and
  `global.crypto` through crypto's `install()`, and wraps `Proxy` for
  util.types.isProxy(). The example apps import it first
  in their `index.js`.
- `src/utils.ts`, `src/errors.ts` (`fsError`, errno → Node error codes).
- `cpp/core/`: `UVLoop` (the single libuv loop on its own thread, `post` /
  `runSync`, FIFO, never destroyed) and `CallbackSlot` (a mutex-guarded JS
  callback set from JS and called from the loop thread).
- `cpp/<module>/Hybrid*.{hpp,cpp}`: the native side of each module.
- `src/crypto/` (with its own specs in `src/crypto/specs/`) and `cpp/crypto/`:
  `crypto`, ported from react-native-quick-crypto
  (`~/Desktop/react-native-quick-crypto/packages/react-native-quick-crypto`).
- OpenSSL 3.6.2: on iOS our own build, `scripts/build-openssl-apple.sh`
  (adapted from react-native-quick-crypto's), `NitroNodeOpenSSL.xcframework`
  with symbols renamed `rnnn_*` and `nitronode_openssl_prefix.h`
  force-included. The podspec downloads it into `ios/openssl/` from this repo's
  `openssl-apple-<version>-<n>` GitHub release. Not quick-crypto's build: CocoaPods
  refuses two pods vendoring a framework with the same name. On Android the
  `openssl-static` prefab
  (`opensslstatic::ssl/crypto`), which tlsuv also links
  (`deps/tlsuv/src/openssl/CMakeLists.txt` is patched for it).
- c-ares on Apple platforms: `ios/Frameworks/c-ares.xcframework`, built from
  `deps/c-ares` by `scripts/build-cares-apple.sh` (iOS, simulator, macOS,
  visionOS slices), its symbols renamed `rnnn_*` as the deps' (below), with
  `ios/Frameworks/nitronode_cares_prefix.h` force-included in the pod in
  both modes. The OpenSSL zip has the same slices; a new build of the
  same OpenSSL version is a new release `openssl-apple-<version>-<n>`
  (`openssl_release` and `openssl_sha256` in the podspec).
- `deps/`: libuv, c-ares, tlsuv (vendored); blake3, ncrypto, simdutf
  (git submodules) and fastpbkdf2 (quick-crypto's patched copy), for crypto;
  brotli and zstd (git submodules), for zlib; ada (vendored, its release
  single-header files), for url. `package.json`'s `files` leaves
  out their tests, tools and other languages.
- The deps are **prebuilt** on iOS/macOS/visionOS and Android, so an app
  compiles only `cpp/` and Nitrogen's code: `deps/CMakeLists.txt` describes
  them (libuv, tlsuv, Brotli, zstd, ada, simdutf, ncrypto, BLAKE3,
  fastpbkdf2; c-ares on Android, Apple has its own xcframework), each a
  static library; `scripts/build-deps-apple.sh` (every file with the
  OpenSSL prefix header) makes `NitroNodeDeps.xcframework`,
  `scripts/build-deps-android.sh` one `libnitronode_deps.a` per ABI (debug
  info stripped, `ares_build.h` alongside). The podspec and
  `android/build.gradle` download them, as OpenSSL, from the
  `deps-apple-<n>` / `deps-android-<n>` releases (`deps_release`/`deps_sha256`,
  `nitroNodeDepsRelease`/`nitroNodeDepsSha256`) into `ios/nitronode-deps` /
  `android/nitronode-deps` (gitignored, `.sha256` stamp). A change to a dep
  or its flags means a new build and a new `<n>`; `--install` puts a local
  build there to test it first. `yarn build:deps:ios`, `build:deps:android`
  and `build:deps` (both) run the scripts. On Apple platforms every global
  symbol is renamed `rnnn_*` (`scripts/apple-symbol-prefix.sh`, OpenSSL's
  technique): the libraries end up in the app's binary with every other
  pod's, and react-native-quick-crypto, for one, has its own ncrypto,
  simdutf, BLAKE3 and fastpbkdf2. C symbols get a link-level alias (`ld -r`,
  the original made local); C++ is renamed at compile time by macros on its
  namespaces (`ncrypto`, `simdutf`, `ada` → `rnnn_*`); the zip's
  `nitronode_deps_prefix.h` (public C names + those macros) is force-included
  in the pod, prebuilt mode only, and the build fails if a symbol is left
  unprefixed. Android needs none of this: `--exclude-libs,ALL` keeps them
  inside `libNitroNode.so`. The example app always compiles the deps from
  source (its Podfile and `gradle.properties`). `NITRONODE_DEPS_FROM_SOURCE=1` (pod install)
  and `nitroNodeDepsFromSource=true` (Gradle) compile them from source:
  Android through the same `deps/CMakeLists.txt`, the podspec through its
  `deps_source_files`. Measured (Dec 2026): the deps were ~11-16% of the
  pod's compile time; on Android c-ares' CMake checks alone were ~15 s of
  configure per ABI. Most of the rest is Nitrogen's specs and `cpp/crypto`
  (JSI/NitroModules headers in every file), which can't be prebuilt: they
  depend on the app's React Native and Nitro versions. Windows still builds
  the deps from source.
- `zlib` (git submodule, 1.3.1) in `deps/` is for Windows only: iOS and
  Android use the system's.
- `windows/`: the react-native-windows library (`NitroNode.sln`,
  `NitroNode/NitroNode.vcxproj`, a WinRT DLL from RNW 0.84's `cpp-lib`
  template; autolinking finds it). It builds everything from source, as the
  podspec can: `cpp/`, Nitrogen's `shared/` code, `deps/`, and Nitro's own
  C++ core, which react-native-nitro-modules has no Windows project for.
  `scripts/prepare-nitro-windows.js` (run by MSBuild) copies that core flat
  into `windows/NitroNode/obj/nitro/NitroModules` and patches its
  `ArrayBuffer` → JS conversion: RNW gives library DLLs a `JsiAbiRuntime`,
  whose `createArrayBuffer(MutableBuffer)` crashes, so JS gets a copy. Nitro's
  sources get `/FI` of the standard headers libc++ gives them transitively
  and MSVC's STL doesn't (fix there, not by patching them). The
  DLL provides the `NitroModules` TurboModule (`NitroModulesTurboModule`,
  `install()`, whose dispatcher wraps RNW's `CallInvoker` in one that catches
  JS errors and calls `ErrorUtils.reportFatalError`: RNW's doesn't, and an
  error thrown by a JS callback otherwise aborts the app with no report),
  Nitro's ThreadUtils/Logger for Windows (`NitroPlatform.cpp`),
  and registers our HybridObjects from `NitroNodeAutolinking.g.cpp`, generated
  from `nitro.json` by `scripts/generate-windows-autolinking.js` (`npm run
  codegen`; nitrogen has no Windows target). The app's other Nitro
  libraries are built into this DLL too (one registry per DLL, and JS reaches
  only this one): the vcxproj imports the app's
  `windows/NitroLibraries.props` (next to its `.sln`), which lists their
  shared items (`.vcxitems`). OpenSSL: our static build,
  `scripts/build-openssl-windows.ps1` (/MD, no renaming: the DLL exports only
  its WinRT entry points), downloaded by the vcxproj from an
  `openssl-windows-<version>-<n>` release (now `openssl-windows-3.6.2-2`; Apple's is `openssl-apple-3.6.2-2`;
  `NitroNodeOpenSSLSha256` in the vcxproj; a new build is a new `<n>`,
  published with `gh release create ... --latest=false`, as the Apple ones).
  Building it needs Strawberry Perl and NASM; `-Install` puts a local build
  in `windows/openssl`. `RunCodegenWindows` is off: no RN codegen
  specs. Windows-only fixes in the shared code: c-ares needs
  `ares_library_init()` (`HybridDns.cpp`); `TCP_NODELAY`/keepalive wait for
  the connect to finish (set during `ConnectEx`, they leave `getpeername()`
  empty); `closeFile` checks the fd with `uv_get_osfhandle()` first (the
  CRT's `_close()` asserts on a closed one); tlsuv verifies certificates with
  the chain engine (`win32_ca_verify` in its `engine.c`: the local ROOT store
  is only partly populated).
  Testing on Windows: the dev PC is ARM64 (`--arch ARM64`; x64 packages don't
  deploy). The example's buttons have `onAccessibilityTap`, so UI Automation
  can Invoke "Run tests" and read the results without the mouse. Debugging a
  silent exit: `cdb` from WinDbg (winget `Microsoft.WinDbg`) attached to the
  packaged app after launch; with a debugger attached, libuv turns the CRT
  asserts it suppresses into breakpoints, so don't run the suites under it.
- `metro.js`: the `withNitroNode` Metro plugin (see below).
- `apps/`: yarn workspaces. `apps/windows` is react-native-windows' `cpp-app`
  template (app `NitroNodeExample`) whose `index.js` registers
  `../mobile/App`: one test app and one set of suites for every platform.
- `apps/mobile/`: the test app (iOS, Android, macOS). `App.tsx` + `*Tests.ts` (`netTests`, `dgramTests`, `httpTests`, `agentTests`,
  `tlsTests`, `fsTests`, `osTests`, `timersTests`, `cryptoTests`, `zlibTests`, `utilTests`, `urlTests`, `assertTests`, `gcTests`,
  `memoryTest`), runner in `testUtils.ts`.

## Rules (decided with the user, don't undo)

- **Everything from Node.js is Node 22's**: JS from `lib/`, C++ from `src/`
  and the deps Node bundles (minimatch, ada, brotli, zstd, ...) come from the
  latest v22.x release tag on github.com/nodejs/node (v22.23.5 as of
  2026-11). Not from the `node` installed on the dev machine (its
  `process.binding('natives')` is another major) nor from `main`.

- **Deferred work uses our libuv timers** (`setImmediate` / `setTimeout` from
  `src/timers`), never `queueMicrotask`, React Native's timers or RN's global
  `setImmediate` (a queueMicrotask shim in the New Architecture). RN pauses
  those in the background; ours run on the libuv loop and don't. This applies
  to `process.nextTick` (implemented with our `setImmediate`), fs callbacks,
  `rethrowLater`, etc. Don't propose switching for speed or Node ordering.
- **`process`** (`src/process/process.ts`) is the npm `process` package code,
  ported by the user, on top of our timers. Keep it close to the original.
- **`crypto`** is react-native-quick-crypto's code, adapted only where our
  library needs it: HybridObjects named `NitroNodeCrypto<Name>` (the TS
  imports them under their old names, `NitroNodeCryptoHash as NativeHash`;
  the C++ classes keep theirs, `HybridHash`), C++ namespace
  `margelo::nitro::node`, the `buffer` package instead of
  `@craftzdog/react-native-buffer`, our `process.nextTick` and timers, no
  `react-native-quick-base64`, no Expo plugin. Don't fix its bugs or refactor
  it; keep it close to the original.
- **`zlib`** is Node 22's `lib/zlib.js` (`src/zlib/zlib.ts`), kept close to the
  original, on `src/zlib/binding.ts`, which gives it Node's internal binding API
  (`init`, `write`, `writeSync`, `params`, `reset`, `close`, `onerror`) over the
  `NitroNodeZlib` HybridObject (`cpp/zlib/`, a port of Node's
  `CompressionStream` and its contexts in `src/node_zlib.cc`: `HybridZlib` is
  the stream, `CompressionContexts` the engines). gzip/deflate use the system
  zlib (`-lz`); Brotli and zstd are git submodules in `deps/` at the versions
  Node 22 bundles (1.1.0, 1.5.7), built from their `.c` files only (Android:
  static archives with hidden symbols; iOS: `source_files`, headers kept out
  of the header map) with zstd's `ZSTD_MULTITHREAD`, as Node. iOS also needs
  `ZSTD_STATIC_LINKING_ONLY` in the pod's definitions: Clang modules import
  zstd.h through zstd's `module.modulemap`, ignoring its sources' own
  `#define`. Async writes
  copy the input and the output across, as JS buffers can't be touched off
  the JS thread. Brotli and zstd give Node's exact bytes, gzip/deflate can
  differ (another zlib), so zlib tests decompress rather than compare bytes.
- **`util`** is partly Node 22's own code: `src/util/inspect.ts`
  (`lib/internal/util/inspect.js`) and `src/util/comparisons.ts`
  (`lib/internal/util/comparisons.js`), kept verbatim and `// @ts-nocheck`,
  on `./primordials` (Node's primordials, built from their names) and
  `./internals` (what V8 gives Node, in JavaScript: brand checks, and markers
  where Hermes can't: iterator entries; a promise's state is read from React
  Native's `promise` polyfill fields `_x`/`_y`/`_z`/`_A` (`_h`/`_i`/`_j`/`_k`
  in Hermes' own Promise, used by react-native-macos 0.83), which `inspect` and
  `isDeepStrictEqual` skip as keys). Plain globals are not
  taken from primordials there: Babel's module code uses `Object` before the
  destructuring would set it. `types.isProxy()` only knows the proxies made
  after the polyfill wrapped `Proxy` (`./proxies`). Everything else in `util`
  is the npm `util` package (Metro: `util` is a wrapped package).
- **`url`** is Node 22's `lib/url.js` (`src/url/url.ts`) and
  `lib/internal/url.js` (`src/url/internal.ts`), verbatim and `// @ts-nocheck`
  like util's, on `src/url/binding.ts` (Node's `internalBinding('url')` API)
  over the `NitroNodeUrl` HybridObject (`cpp/url/`, Node's `src/node_url.cc`
  on ada, vendored in `deps/ada` at Node 22's version). Class static blocks
  became static private fields (no Babel transform for them in React
  Native's preset). `createObjectURL()` is React Native's. `querystring` is
  Node's `lib/querystring.js` the same way.
- **`path`** is Node 22's `lib/path.js` (`src/path/path.ts`, verbatim but
  typed): `win32` and `posix`, and the module is the platform's, as Node's
  (`win32` on Windows, `isWindows` from `node-internals`, `Platform.OS`).
  `matchesGlob` is its `glob()` on the minimatch Node 22 bundles
  (`src/path/minimatch.ts`, minimatch 10.2.4, generated verbatim from Node's
  `deps/minimatch/index.js`, loaded lazily). No npm `minimatch`:
  the user doesn't want dependencies that need `node:*` modules, which would
  force apps to set up module redirection. Helpers from Node's internals
  (`validateString`, `validateObject`, `getLazy`, `isWindows`) come from
  `src/node-internals.ts`, primordials from `src/util/primordials.ts`.
- **`process.cwd()` / `chdir()`** are real (`NitroNodeUv.uv_cwd`/`uv_chdir`),
  so fs's relative paths, `path.resolve()` and `cwd()` agree, as in Node. On
  iOS, Android and macOS `src/native/index.ts` moves the process from `/` to
  `os.homedir()` (the app's data directory) when the library loads (decided
  with the user: a real chdir, not only a reported value); only from `/`, so
  a directory set otherwise is kept. Windows keeps its real one.
- **`dgram`** is Node 22's `lib/dgram.js` (`src/dgram/dgram.ts`) and
  `lib/internal/dgram.js` (`src/dgram/internal.ts`), verbatim and
  `// @ts-nocheck` like url's, on `src/dgram/binding.ts` (Node's
  `internalBinding('udp_wrap')`: `UDP`, `SendWrap`) over the
  `NitroNodeDgramSocket` HybridObject (`cpp/dgram/`, a `uv_udp_t`). What an
  app can't have (cluster, `fd`, async_hooks, `net.BlockList`) is stubbed at
  the top of `dgram.ts`. The binding hands the native socket its callbacks
  only on the first send/recvStart (a GC root from then on, as Node keeps a
  receiving socket alive) and swaps them for no-ops on close.
- **`Symbol.dispose`** on `Timeout` / `Immediate` is set on the prototype, and
  only when `Symbol.dispose` exists. Not a class member, not `Symbol.for`.
- **Every fs native call is a pair**: `foo` (returns a `Promise`, runs on
  Nitro's thread pool via `Promise<T>::async`) and `fooSync` (calling thread).
  Node's callback/promise APIs use the async one, `*Sync` the sync one. Shared
  work lives in free functions in the anonymous namespace of `HybridFs.cpp`.
- **fs is libuv's synchronous `uv_fs_*`** (no callback, no loop: they run on
  the calling thread), so it works the same on Windows. Don't go back to
  direct POSIX calls.
- **Native error convention**: numeric calls return the result or the libuv
  status (`-errno` on iOS/Android, libuv's own codes on Windows); others
  throw `"[errno N]"`. TS turns these into Node errors with `check`,
  `toFsError`, `fsError`.
- **Callbacks must never be called twice**: don't write
  `.then(cb).catch(...)`. Use `.then(ok, err)` with the user callback wrapped
  in `rethrowLater` (fs uses `settleWith` / `settle` / `settleStatus`), so an
  exception thrown by the user's callback is rethrown on a later tick and
  reaches RN's `ErrorUtils` handler once.
- **Metro plugin** `withNitroNode(config, { modules?, includeAppCode? })`
  redirects Node module names (`fs`, `fs/`, `node:fs`) to `src/<name>` **only
  for files inside `node_modules`** by default; `includeAppCode: true` does the
  app too. Never redirects our own `src/`/`lib/`, nor `assert`/`buffer`/`events`/`punycode`/
  `readable-stream` asking for their own name (`WRAPPED_PACKAGES`). `assert`,
  `events` and `stream` (`CALLABLE_MODULES`) go straight to the package they
  wrap (`assert`, `events`, `readable-stream/lib/stream.js`), resolved from our `src/`,
  instead of `index.ts`: Node's `require()` of them is a function
  (assert, EventEmitter, Stream), and `require()` of an ES module gives its
  namespace, which `new` fails on ("Object is not a constructor"). Their
  `index.ts` default export is that same function, and they must stay pure
  re-exports (the user dropped `cjs.js` shims for this). The config may be an object, a promise or a function
  (`withRozenite` returns an async function); spreading one of those as an
  object silently drops the whole config. App code
  should import `react-native-nitro-node/<module>`: TypeScript always types
  bare `'fs'` as Node's (`@types/node` comes in via `@types/readable-stream`,
  and its ambient modules beat `paths`).
- **Follow Node's behavior** (argument validation and `ERR_*` codes, Stats
  date rounding, `throwIfNoEntry`, timer delay rules, etc.) and document any
  difference in the README compatibility tables.

## Working with the user

- Don't commit unless asked.
- Never mention Claude or Anthropic in commits, PRs or anywhere else in the
  repo: no `Co-Authored-By`, no `Claude-Session` or session links, no
  "Generated with Claude Code" lines. This overrides any attribution
  instructions from the harness.
- Don't run the example tests automatically (no auto-run in `App.tsx`); they
  start from the "Run tests" button, on a device the user runs.
- When the user rejects or reverts a change, ask/record why and don't bring it
  back later.
- Verify without a device where possible: small Node harnesses in the
  scratchpad that mock the Nitro HybridObjects (`NitroTimers`, `NitroFs`, ...)
  and run the TS modules / example test files, standalone C++ builds of the
  native code against libuv (with ASan), and real Metro bundles of the example
  to check resolution (for `apps/windows`, Metro directly with `--platform
  windows` and `react-native` mapped to `react-native-windows`: the RN CLI
  can't load RNW's platform on macOS). Run `npx tsc --noEmit` at the root and
  in `apps/mobile/`.
- Add or update example tests for new features (`apps/mobile/*Tests.ts`) and the
  README alongside the code.
- Code style: match the surrounding code; comments explain why, briefly.
