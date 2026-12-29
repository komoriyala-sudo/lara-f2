#!/usr/bin/env python3
import hashlib
import os
import plistlib
import sys
import zipfile

MACHO_MAGICS = {
    b"\xfe\xed\xfa\xcf",
    b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe",
}

def die(msg: str) -> None:
    print(f"validate_ipa: FAIL: {msg}", file=sys.stderr)
    sys.exit(1)

def main() -> int:
    if len(sys.argv) != 2:
        die("usage: validate_ipa.py <path-to-ipa>")
    path = sys.argv[1]
    if not os.path.isfile(path):
        die(f"file not found: {path}")
    size = os.path.getsize(path)
    if size <= 1024 * 1024:
        die(f"file too small ({size} bytes; expected > 1 MiB)")
    with open(path, "rb") as f:
        head = f.read(4)
    if head != b"PK\x03\x04":
        die(f"invalid zip magic: {head!r}")
    with zipfile.ZipFile(path, "r") as zf:
        bad = zf.testzip()
        if bad is not None:
            die(f"corrupt zip entry: {bad}")
        names = zf.namelist()
        for n in names:
            if n.startswith("/") or ".." in n.split("/"):
                die(f"unsafe zip entry path: {n}")
            if os.path.basename(n) == "xcodebuild.log":
                die(f"xcodebuild.log found inside IPA: {n}")
        apps = sorted({
            "/".join(n.split("/")[:2])
            for n in names
            if n.startswith("Payload/") and n.count("/") >= 1 and n.split("/")[1].endswith(".app")
        })
        if len(apps) != 1:
            die(f"expected exactly 1 Payload/*.app, found: {apps}")
        app_prefix = apps[0] + "/"
        plist_name = app_prefix + "Info.plist"
        if plist_name not in names:
            die(f"missing {plist_name}")
        plist = plistlib.loads(zf.read(plist_name))
        bundle_id = plist.get("CFBundleIdentifier")
        executable = plist.get("CFBundleExecutable")
        if not bundle_id:
            die("empty CFBundleIdentifier in Info.plist")
        if not executable:
            die("empty CFBundleExecutable in Info.plist")
        exec_name = app_prefix + executable
        if exec_name not in names:
            die(f"missing main executable: {exec_name}")
        if zf.read(exec_name)[:4] not in MACHO_MAGICS:
            die(f"main executable is not Mach-O: {exec_name}")
        if os.environ.get("REQUIRE_SHIMS", "0") == "1":
            for s in ("TweakCorePathShim.dylib", "TweakCoreCompat.dylib", "TweakCoreHook.dylib"):
                sn = app_prefix + "TweakCoreShims/" + s
                if sn not in names:
                    die(f"missing required shim: {sn}")
                if zf.read(sn)[:4] not in MACHO_MAGICS:
                    die(f"shim is not Mach-O: {sn}")
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    print(f"validate_ipa: OK path={path} size={size} sha256={h.hexdigest()} bundle_id={bundle_id}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
