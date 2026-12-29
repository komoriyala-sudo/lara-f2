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


def sub1(pattern, repl, text, label, errors):
    matches = len(re.findall(pattern, text, flags=re.S))
    if matches != 1:
        errors.append(f"anchor not found or ambiguous: {label} (matches={matches})")
        return text
    new, _ = re.subn(pattern, repl, text, count=1, flags=re.S)
    return new


def run_lifecycle_patch() -> int:
    lifecycle = pathlib.Path(__file__).with_name("patch_lifecycle.py")
    if not lifecycle.exists():
        print("patch_laramgr: ERROR missing patch_lifecycle.py", file=sys.stderr)
        return 1
    try:
        subprocess.run([sys.executable, str(lifecycle)], check=True)
        return 0
    except Exception as exc:  # pragma: no cover
        print("patch_laramgr: ERROR lifecycle patch failed:", exc, file=sys.stderr)
        return 1


def main() -> int:
    s = TARGET.read_text()
    if "SavedConfigStore.shared.record" in s:
        count = s.count("SavedConfigStore.shared.record")
        if count != 4:
            print(f"patch_laramgr: ERROR partial wire detected (count={count})", file=sys.stderr)
            return 1
        print("patch_laramgr: already wired (4 record calls verified)")
        return run_lifecycle_patch()

    errors = []

    # 1) capture source bytes once in the (target:source:) overload
    s = sub1(
        r"(func lara_overwritefile\(target: String, source: String, fallback_vfs: Bool = true\) -> \(ok: Bool, message: String\) \{\n)",
        r"\1        let sourceData = try? Data(contentsOf: URL(fileURLWithPath: source))\n",
        s, "sourceData capture", errors)

    # 2) sbx success in (target:source:)
    s = sub1(
        r"(func lara_overwritefile\(target: String, source: String.*?if result\.ok \{\n)(\s*)(return result\n)",
        r"\1\2if let sourceData {\n\2    SavedConfigStore.shared.record(target: target, data: sourceData)\n\2}\n\2\3",
        s, "sbx ok (source)", errors)

    # 3) vfs success in (target:source:)
    s = sub1(
        r"(let ok = vfsoverwritefromlocalpath\(target: target, source: source\)\n)(\s*return ok \?)",
        r"\1        if ok, let sourceData {\n            SavedConfigStore.shared.record(target: target, data: sourceData)\n        }\n\2",
        s, "vfs ok (source)", errors)

    # 4) sbx success in (target:data:)
    s = sub1(
        r'(let result = sbxready \? sbxoverwrite\(path: target, data: data\) : \(false, "sbx not ready"\)\n\s*if result\.0 \{\n)(\s*)(return result\n)',
        r"\1\2SavedConfigStore.shared.record(target: target, data: data)\n\2\3",
        s, "sbx ok (data)", errors)

    # 5) vfs success in (target:data:)
    s = sub1(
        r"(let ok = vfsoverwritewithdata\(target: target, data: data\)\n)(\s*return ok \?)",
        r"\1        if ok {\n            SavedConfigStore.shared.record(target: target, data: data)\n        }\n\2",
        s, "vfs ok (data)", errors)

    if errors:
        for err in errors:
            print("patch_laramgr: ERROR", err, file=sys.stderr)
        return 1

    TARGET.write_text(s)
    print("patch_laramgr: wired", s.count("SavedConfigStore.shared.record"), "record call(s)")
    return run_lifecycle_patch()


if __name__ == "__main__":
    sys.exit(main())
