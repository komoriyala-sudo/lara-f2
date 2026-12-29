#!/usr/bin/env python3
"""Wire SavedConfigStore.shared.record(...) into laramgr.lara_overwritefile.

Called from scripts/build_ipa.sh after the Prometheus overlay has been copied in
(lara/classes/SavedConfigStore.swift). Idempotent: does nothing if already wired.
Also chains scripts/patch_lifecycle.py (background carrier suspension fix).
"""

import pathlib
import re
import subprocess
import sys

TARGET = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "lara/classes/laramgr.swift")


def sub1(pattern, repl, text, label):
    new, n = re.subn(pattern, repl, text, count=1, flags=re.S)
    if n != 1:
        print(f"patch_laramgr: WARN anchor not found: {label}")
    return new


def run_lifecycle_patch() -> None:
    lifecycle = pathlib.Path(__file__).with_name("patch_lifecycle.py")
    if not lifecycle.exists():
        return
    try:
        subprocess.run([sys.executable, str(lifecycle)], check=False)
    except Exception as exc:  # pragma: no cover
        print("patch_laramgr: lifecycle patch skipped:", exc)


def main() -> int:
    s = TARGET.read_text()
    if "SavedConfigStore.shared.record" in s:
        print("patch_laramgr: already wired")
        run_lifecycle_patch()
        return 0

    # 1) capture source bytes once in the (target:source:) overload
    s = sub1(
        r"(func lara_overwritefile\(target: String, source: String, fallback_vfs: Bool = true\) -> \(ok: Bool, message: String\) \{\n)",
        r"\1        let sourceData = try? Data(contentsOf: URL(fileURLWithPath: source))\n",
        s, "sourceData capture")

    # 2) sbx success in (target:source:)
    s = sub1(
        r"(func lara_overwritefile\(target: String, source: String.*?if result\.ok \{\n)(\s*)(return result\n)",
        r"\1\2if let sourceData {\n\2    SavedConfigStore.shared.record(target: target, data: sourceData)\n\2}\n\2\3",
        s, "sbx ok (source)")

    # 3) vfs success in (target:source:)
    s = sub1(
        r"(let ok = vfsoverwritefromlocalpath\(target: target, source: source\)\n)(\s*return ok \?)",
        r"\1        if ok, let sourceData {\n            SavedConfigStore.shared.record(target: target, data: sourceData)\n        }\n\2",
        s, "vfs ok (source)")

    # 4) sbx success in (target:data:)
    s = sub1(
        r'(let result = sbxready \? sbxoverwrite\(path: target, data: data\) : \(false, "sbx not ready"\)\n\s*if result\.0 \{\n)(\s*)(return result\n)',
        r"\1\2SavedConfigStore.shared.record(target: target, data: data)\n\2\3",
        s, "sbx ok (data)")

    # 5) vfs success in (target:data:)
    s = sub1(
        r"(let ok = vfsoverwritewithdata\(target: target, data: data\)\n)(\s*return ok \?)",
        r"\1        if ok {\n            SavedConfigStore.shared.record(target: target, data: data)\n        }\n\2",
        s, "vfs ok (data)")

    TARGET.write_text(s)
    print("patch_laramgr: wired", s.count("SavedConfigStore.shared.record"), "record call(s)")
    run_lifecycle_patch()
    return 0


if __name__ == "__main__":
    sys.exit(main())
