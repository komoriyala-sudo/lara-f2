#!/bin/bash
set -euo pipefail

ROOT="$PWD"
# Target arm64 (not arm64e): the open-source Swift 6.4.4 toolchain used here emits
# incomplete pointer-authentication code for arm64e, which makes the device runtime
# crash in autda/EXC_ARM_PAC_FAIL at launch. arm64 binaries carry no PAC and run fine
# on arm64e hardware. Override with ARCH=arm64e once the toolchain is fixed.
ARCH="${ARCH:-arm64}"
mkdir -p build
[ -f build/xcodebuild.log ] && mv -f build/xcodebuild.log build/xcodebuild.prev.log
rm -rf build/lara.xcarchive build/Payload
# Preserve existing build/lara.ipa until a new IPA passes validation.

die() { echo "::error::$*" >&2; exit 1; }

verify_pin() {
  local dir="$1" sha="$2" name="$3"
  [ "$(git -C "$dir" rev-parse HEAD)" = "$sha" ] || die "$name HEAD != pinned $sha"
  [ -z "$(git -C "$dir" status --porcelain)" ] || die "$name cache dirty: $dir"
}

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
git -C .build/zsign-src checkout -q "$ZSIGN_SHA" || die "zsign checkout $ZSIGN_SHA failed"
verify_pin .build/zsign-src "$ZSIGN_SHA" zsign

if [ ! -d .build/openssl-pkg/.git ]; then
  git clone -q --depth 1 $GH_BASE/krzyzanowskim/OpenSSL.git .build/openssl-pkg
fi
git -C .build/openssl-pkg fetch -q --depth 1 origin "$OPENSSL_SHA" || true
git -C .build/openssl-pkg checkout -q "$OPENSSL_SHA" || die "OpenSSL checkout $OPENSSL_SHA failed"
verify_pin .build/openssl-pkg "$OPENSSL_SHA" OpenSSL

cp .build/openssl-pkg/iphoneos/lib/libcrypto.a "$VENDOR/openssl/lib/"
cp .build/openssl-pkg/iphoneos/lib/libssl.a "$VENDOR/openssl/lib/"
rm -rf "$VENDOR/openssl/include/openssl"
cp -R .build/openssl-pkg/iphoneos/include/OpenSSL "$VENDOR/openssl/include/openssl"
cp scripts/zsign_shim/zsign_shim.h "$VENDOR/zsign/include/zsign_shim.h"

echo "Vendored zsign + OpenSSL"
echo

# ---------------------------------------------------------------------------
# Vendor: hotd0g (from Cyanide, AGPL-3.0) + worse_query (GPL-3.0, already in tree)
# ---------------------------------------------------------------------------
CYANIDE_SHA="b068b6151e111feb7f6e4a3a83774b51c9ce54e4"
if [ ! -d .build/cyanide-src/.git ]; then
  git clone -q $GH_BASE/kolbicz/Cyanide-terminus.git .build/cyanide-src
fi
git -C .build/cyanide-src fetch -q --depth 1 origin "$CYANIDE_SHA" || true
git -C .build/cyanide-src checkout -q "$CYANIDE_SHA" || die "Cyanide checkout $CYANIDE_SHA failed"
verify_pin .build/cyanide-src "$CYANIDE_SHA" Cyanide
mkdir -p lara/classes/wq
for f in WQHotdog.h WQHotdog.m file_access.h file_access.m; do
  SRC=".build/cyanide-src/Cyanide/utils/$f"
  [ -f "$SRC" ] || die "Cyanide overlay missing $SRC"
  TMP="lara/classes/wq/$f.tmp.$$"
  sed '/LogTextView\.h/d' "$SRC" > "$TMP" || { rm -f "$TMP"; die "Cyanide sed failed for $f"; }
  mv -f "$TMP" "lara/classes/wq/$f"
done
echo "Vendored hotd0g (Cyanide)"
echo

# ---------------------------------------------------------------------------
# Overlay features from Prometheus (lara-f2-bundle, GPL-3.0):
#   - Fluidity wallpaper zoom
#   - SavedConfigStore (replay saved file overwrites / "Apply Saved Config")
#   - LiquidGlassStateStore (saved Liquid Glass selections)
#   - 2370-entry trilingual Localizable.strings
# Set SKIP_PROMETHEUS=1 to skip the overlay.
# ---------------------------------------------------------------------------
PROM_SHA="9c975a30f3692ed45c636d9cf4b77569424b92a4"
if [ "${SKIP_PROMETHEUS:-0}" != "1" ]; then
  if [ ! -d .build/prom-src/.git ]; then
    git clone -q -b lara-f2-bundle "$GH_BASE/yc2334756386-tech/Prometheus.git" .build/prom-src || die "Prometheus clone failed"
  fi
  git -C .build/prom-src fetch -q --depth 1 origin "$PROM_SHA" || true
  git -C .build/prom-src checkout -q "$PROM_SHA" || die "Prometheus checkout $PROM_SHA failed"
  verify_pin .build/prom-src "$PROM_SHA" Prometheus
  for f in \
    lara/classes/SavedConfigStore.swift \
    lara/classes/fluidity/FluidityAnimationController.swift \
    lara/views/tweaks/fluidity/FluidityTweakView.swift \
    lara/views/tweaks/liquidglass/LiquidGlassStateStore.swift \
    lara/views/tweaks/liquidglass/LiquidGlassView.swift \
    lara/en.lproj/Localizable.strings \
    lara/zh-Hans.lproj/Localizable.strings \
    lara/zh-Hant.lproj/Localizable.strings; do
    if [ -f ".build/prom-src/$f" ]; then
      cp ".build/prom-src/$f" "$f" || die "Prometheus overlay copy failed: $f"
    else
      die "Prometheus overlay missing $f"
    fi
  done
  python3 scripts/patch_laramgr.py || die "patch_laramgr failed"
  echo "Overlaid Prometheus features (fluidity wallpaper zoom, saved config, liquid glass state, localization 2370)"
fi

# ---------------------------------------------------------------------------
# TweakCore (ported from nyushagn12/Hvrizxn, GPL-3.0):
#   TCVirtualFS + TCDeb (virtual /var/jb rootfs + .deb installer) and the
#   three shim dylibs (PathShim / Compat / Hook) compiled from source.
# Set SKIP_TWEAKCORE=1 to skip.
# ---------------------------------------------------------------------------
HVR_SHA="5887bee71aa45bc2802197ff5d2390c94150e23b"
if [ "${SKIP_TWEAKCORE:-0}" != "1" ]; then
  if [ ! -d .build/hvrizxn-src/.git ]; then
    git clone -q "$GH_BASE/nyushagn12/Hvrizxn.git" .build/hvrizxn-src || die "Hvrizxn clone failed"
  fi
  git -C .build/hvrizxn-src fetch -q --depth 1 origin "$HVR_SHA" || true
  git -C .build/hvrizxn-src checkout -q "$HVR_SHA" || die "Hvrizxn checkout $HVR_SHA failed"
  verify_pin .build/hvrizxn-src "$HVR_SHA" Hvrizxn
  mkdir -p lara/classes/tc .build/tc-shims
  for f in TCVirtualFS.h TCVirtualFS.m TCDeb.h TCDeb.m; do
    cp ".build/hvrizxn-src/Hvrizxn/TweakCore/$f" "lara/classes/tc/$f" || die "Hvrizxn overlay missing $f"
  done
  for f in TweakCorePathShim.m TweakCoreCompat.m TweakCoreHook.m; do
    cp ".build/hvrizxn-src/Tweaks/$f" ".build/tc-shims/$f" || die "Hvrizxn shim source missing $f"
  done
  echo "Vendored TweakCore (TCVirtualFS, TCDeb, shims)"
fi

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
  echo "::error::xcodebuild failed ($XCODE_RC); log saved at build/xcodebuild.log" >&2
  tail -80 "$PWD/build/xcodebuild.log" || true
  exit "$XCODE_RC"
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
if [ "${SKIP_TWEAKCORE:-0}" != "1" ]; then
  [ -d .build/tc-shims ] || die "tc-shims missing (TweakCore overlay incomplete)"
  SHIMDIR="$PWD/build/Payload/lara.app/TweakCoreShims"
  mkdir -p "$SHIMDIR"
  for name in TweakCorePathShim TweakCoreCompat TweakCoreHook; do
    xcrun --sdk iphoneos clang -arch arm64e -miphoneos-version-min=16.0 \
      -isysroot "$SDK" -dynamiclib -fobjc-arc -O2 \
      -framework Foundation \
      ".build/tc-shims/$name.m" -o "$SHIMDIR/$name.dylib" \
      || die "shim $name failed to build"
    [ -f "$SHIMDIR/$name.dylib" ] || die "shim missing after build: $name.dylib"
  done
  ls -l "$SHIMDIR" || true
else
  # Never package stale shims from a previous build when TweakCore is skipped.
  rm -rf "$PWD/build/Payload/lara.app/TweakCoreShims"
fi

if command -v ldid >/dev/null 2>&1; then
  ldid -SConfig/lara.entitlements "$PWD/build/Payload/lara.app/lara"
  echo "ldid=sealed" > build/build-info.txt
elif [ "${REQUIRE_LDID:-0}" = "1" ]; then
  die "ldid required (REQUIRE_LDID=1) but not found"
else
  echo "ldid not found: packaging unsigned IPA without an entitlement seal"
  echo "ldid=absent-unsigned" > build/build-info.txt
fi

TMP_IPA="$PWD/build/.lara.ipa.tmp.$$"
rm -f "$TMP_IPA"
(cd "$PWD/build" && /usr/bin/zip -qry "$TMP_IPA" Payload) || { rm -f "$TMP_IPA"; die "zip failed"; }
python3 scripts/validate_ipa.py "$TMP_IPA" || { rm -f "$TMP_IPA"; die "IPA validation failed; previous build/lara.ipa untouched"; }
mv -f "$TMP_IPA" "$PWD/build/lara.ipa"
shasum -a 256 build/lara.ipa | tee build/lara.ipa.sha256

echo
echo "build successful!"
echo "ipa at: build/lara.ipa"
exit 0
