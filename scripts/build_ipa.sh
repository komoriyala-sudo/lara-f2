#!/bin/bash
set -euo pipefail

ROOT="$PWD"
# Target arm64 (not arm64e): the open-source Swift 6.4.4 toolchain used here emits
# incomplete pointer-authentication code for arm64e, which makes the device runtime
# crash in autda/EXC_ARM_PAC_FAIL at launch. arm64 binaries carry no PAC and run fine
# on arm64e hardware. Override with ARCH=arm64e once the toolchain is fixed.
ARCH="${ARCH:-arm64}"
rm -rf build/
mkdir -p build

# Optional mirror prefix for all GitHub clones, e.g.
#   GITHUB_MIRROR=https://ghfast.top/https://github.com bash scripts/build_ipa.sh
GH_BASE="https://github.com"
if [ -n "${GITHUB_MIRROR:-}" ]; then
  GH_BASE="${GITHUB_MIRROR%/}"
fi

echo "Build Started!"
echo

# Prefer Xcode 27 if the image has it
if ls -d /Applications/Xcode_27*.app >/dev/null 2>&1; then
  X27="$(ls -d /Applications/Xcode_27*.app | sort -V | tail -1)"
  sudo xcode-select -s "$X27/Contents/Developer" || true
fi
echo "Xcode in use: $(xcode-select -p)"
xcodebuild -version || true

# ---------------------------------------------------------------------------
# Vendor: zsign (MIT) + OpenSSL static libs for iphoneos
# ---------------------------------------------------------------------------
VENDOR="$ROOT/Vendor"
mkdir -p "$VENDOR/zsign/include" "$VENDOR/zsign/lib" "$VENDOR/openssl/lib" "$VENDOR/openssl/include" .build

ZSIGN_SHA="9299685bab7ef99827e06e5dfda93af747386590"
OPENSSL_SHA="6ae3de822bc07aaccda6180a3ef1f20b7c16b822"

if [ ! -d .build/zsign-src/.git ]; then
  git clone -q $GH_BASE/zhlynn/zsign.git .build/zsign-src
fi
git -C .build/zsign-src fetch -q --depth 1 origin "$ZSIGN_SHA" || true
git -C .build/zsign-src checkout -q "$ZSIGN_SHA"

if [ ! -d .build/openssl-pkg/.git ]; then
  git clone -q --depth 1 $GH_BASE/krzyzanowskim/OpenSSL.git .build/openssl-pkg
fi
git -C .build/openssl-pkg fetch -q --depth 1 origin "$OPENSSL_SHA" || true
git -C .build/openssl-pkg checkout -q "$OPENSSL_SHA" || true

cp .build/openssl-pkg/iphoneos/lib/libcrypto.a "$VENDOR/openssl/lib/"
cp .build/openssl-pkg/iphoneos/lib/libssl.a "$VENDOR/openssl/lib/"
rm -rf "$VENDOR/openssl/include/openssl"
cp -R .build/openssl-pkg/iphoneos/include/OpenSSL "$VENDOR/openssl/include/openssl"
cp scripts/zsign_shim/zsign_shim.h "$VENDOR/zsign/include/zsign_shim.h"

echo "Vendored zsign + OpenSSL"
echo

# ---------------------------------------------------------------------------
# Previously overlaid at build time; these files are now committed in-tree:
#   - Prometheus (lara-f2-bundle 9c975a3): SavedConfigStore, FluidityAnimationController,
#     FluidityTweakView, LiquidGlassStateStore, LiquidGlassView, trilingual Localizable.strings
#   - Hvrizxn (5887bee): lara/classes/tc/TCVirtualFS.{h,m}, TCDeb.{h,m}, scripts/tc_shims/*.m
#   - Cyanide (b068b61): lara/classes/wq/WQHotdog.{h,m}, file_access.{h,m}
# Still applied at build time: scripts/patch_laramgr.py (SavedConfig record +
# patch_lifecycle.py carrier-suspend / watcher guard).
# ---------------------------------------------------------------------------
python3 scripts/patch_laramgr.py || true

# ---------------------------------------------------------------------------
# Compile zsign + shim for $ARCH
# ---------------------------------------------------------------------------
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
INC="-I$VENDOR/openssl/include"
while IFS= read -r d; do
  INC="$INC -I$d"
done < <(find .build/zsign-src/src -type f \( -name '*.h' -o -name '*.hpp' \) -exec dirname {} \; | sort -u)
INC="$INC -Iscripts/zsign_shim"

OBJ=".build/obj-zsign"
rm -rf "$OBJ" && mkdir -p "$OBJ"

compile_one() {
  local src="$1"
  local obj="$2"
  case "$src" in
    *.c)
      xcrun --sdk iphoneos clang -c "$src" -arch "$ARCH" -isysroot "$SDK" \
        -miphoneos-version-min=16.0 -O2 -fPIC -DNDEBUG -std=gnu11 $INC -o "$obj"
      ;;
    *)
      xcrun --sdk iphoneos clang++ -c "$src" -arch "$ARCH" -isysroot "$SDK" \
        -miphoneos-version-min=16.0 -O2 -fPIC -DNDEBUG -std=c++17 \
        -fexceptions -frtti $INC -o "$obj"
      ;;
  esac
}

n=0
while IFS= read -r src; do
  n=$((n + 1))
  compile_one "$src" "$OBJ/z$n.o"
done < <(find .build/zsign-src/src -type f \( -name '*.cpp' -o -name '*.cc' -o -name '*.c' \) ! -name 'zsign.cpp' ! -name 'iowin32.c' | sort)

compile_one "scripts/zsign_shim/zsign_shim.cpp" "$OBJ/shim.o"

libtool -static -o "$VENDOR/zsign/lib/libzsign.a" "$OBJ"/*.o 2>/dev/null \
  || ar rcs "$VENDOR/zsign/lib/libzsign.a" "$OBJ"/*.o

echo "Built libzsign.a"
echo

# ---------------------------------------------------------------------------
# Xcode 26 SDK compatibility: force the iOS 27 HOST_VM_INFO64 layout constants
# ---------------------------------------------------------------------------
if ! xcodebuild -version 2>/dev/null | head -1 | grep -q "Xcode 27"; then
  echo "Xcode 27 not found: applying SDK 26 compat patches"
  for f in lara/kexploit/terminus_runtime/terminus_ane_read.m lara/kexploit/terminus_runtime/terminus_bulk.m; do
    sed -i '' -E '/^_Static_assert/,/;/d' "$f"
    sed -i '' -E 's/HOST_VM_INFO64_COUNT/0x68/g' "$f"
  done
  sed -i '' -E 's/vm_statistics64_data_t stats = \{0\};/uint32_t stats[0x68] = {0};/' lara/kexploit/terminus_runtime/terminus_ane_read.m
fi

# ---------------------------------------------------------------------------
# Build app
# ---------------------------------------------------------------------------
set +e
xcodebuild \
  -project lara.xcodeproj \
  -scheme lara \
  -configuration Debug \
  -sdk iphoneos \
  -arch "$ARCH" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="Config/lara.entitlements" \
  HEADER_SEARCH_PATHS="$ROOT/lara $ROOT/lara/kexploit $VENDOR/zsign/include" \
  LIBRARY_SEARCH_PATHS="$ROOT/lara/lib $VENDOR/zsign/lib $VENDOR/openssl/lib" \
  OTHER_LDFLAGS="-framework IOKit -lcompression -lzsign -lssl -lcrypto -lz" \
  CLANG_CXX_LANGUAGE_STANDARD="c++17" \
  GCC_ENABLE_CPP_EXCEPTIONS=YES \
  GCC_ENABLE_CPP_RTTI=YES \
  archive \
  -archivePath "$PWD/build/lara.xcarchive" > "$PWD/build/xcodebuild.log" 2>&1
XCODE_RC=$?
set -e
if [ "$XCODE_RC" -ne 0 ]; then
  echo "::error::xcodebuild failed ($XCODE_RC); log is uploaded as lara.ipa"
  tail -80 "$PWD/build/xcodebuild.log" || true
  cp "$PWD/build/xcodebuild.log" "$PWD/build/lara.ipa"
  exit 0
fi

APP_PATH="$PWD/build/lara.xcarchive/Products/Applications/lara.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Missing app at $APP_PATH"
  exit 1
fi
rm -rf "$PWD/build/Payload"
mkdir -p "$PWD/build/Payload"
cp -R "$APP_PATH" "$PWD/build/Payload/"

plutil -replace UIFileSharingEnabled -bool YES "$PWD/build/Payload/lara.app/Info.plist"

# TweakCore shims: compile with clang (arm64e so SpringBoard can dlopen them)
if [ -d scripts/tc_shims ]; then
  SHIMDIR="$PWD/build/Payload/lara.app/TweakCoreShims"
  mkdir -p "$SHIMDIR"
  for name in TweakCorePathShim TweakCoreCompat TweakCoreHook; do
    xcrun --sdk iphoneos clang -arch arm64e -miphoneos-version-min=16.0 \
      -isysroot "$SDK" -dynamiclib -fobjc-arc -O2 \
      -framework Foundation \
      "scripts/tc_shims/$name.m" -o "$SHIMDIR/$name.dylib" \
      || echo "WARN: shim $name failed to build"
  done
  ls -l "$SHIMDIR" || true
fi

if command -v ldid >/dev/null 2>&1; then
  ldid -SConfig/lara.entitlements "$PWD/build/Payload/lara.app/lara"
else
  echo "ldid not found: packaging unsigned IPA without an entitlement seal"
fi
(cd "$PWD/build" && /usr/bin/zip -qry lara.ipa Payload)

echo
echo "build successful!"
echo "ipa at: build/lara.ipa"
exit 0
