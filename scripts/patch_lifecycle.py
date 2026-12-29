#!/usr/bin/env python3
"""Endorphin: make backgrounding always close the socket carrier.

Upstream lara-f2 keeps the socket carrier alive on Terminus/MTE runtime so the
foreground resume is instant.  On MTE carrier-only devices (A18/A19) that means
an app-switcher SIGKILL closes our unix socket while the fake mbuf is still
installed -> kernel panic in sbflush (#94).  This patch:

  1. suspendForBackground(): always call ds_suspend_carrier().
  2. handleSceneBecameActive() / resumeAfterBackground(): if the carrier cannot
     be reopened (expected in carrier-only mode) tear down with ds_fini() and
     reset the state so the home button runs the exploit again.
  3. run(): refuse to start a second exploit chain while the watcher daemon owns
     the KRW session (EndorphinWatcher.ping()).

Idempotent; called from scripts/build_ipa.sh (via patch_laramgr.py).
"""

import pathlib
import re
import sys

TARGET = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "lara/classes/laramgr.swift")

SUSPEND_RE = re.compile(
    r"            if ds_mte_carrier_only\(\) != 0 \|\| ds_terminus_runtime_ready\(\) != 0 \{.*?"
    r"\n            \} else \{\n                ds_suspend_carrier\(\)\n            \}\n",
    re.S,
)

SUSPEND_NEW = (
    "            // Endorphin: always close the socket carrier on background. Keeping it\n"
    "            // active while the app sat in the app switcher meant an app-switcher\n"
    "            // SIGKILL closed our socket with the fake mbuf still installed, which\n"
    "            // panics the kernel in sbflush (#94).\n"
    "            ds_suspend_carrier()\n"
)

OLD_FAST = '''                    rcLastError = "Background resume failed (\\(rr)); retrying."
                    logmsg("lifecycle foreground: fast resume failed (\\(rr)); scheduling retry")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                        guard let self, self.sceneIsActive, self.dsready,
                              !self.backgroundSuspendInFlight, !self.lifecycleTeardownInFlight else { return }
                        self.handleSceneBecameActive()
                    }
'''

NEW_FAST = '''                    // Endorphin: the carrier was closed on background and cannot be
                    // reopened in carrier-only mode; tear down so the home button can
                    // run the exploit again.
                    logmsg("lifecycle foreground: carrier resume failed (\\(rr)); full reset — tap 激活 again")
                    rcLastError = nil
                    wasDsReadyBeforeLifecycle = false
                    wasRcReadyBeforeLifecycle = false
                    self.cleanupQueue.async { [weak self] in
                        ds_fini()
                        DispatchQueue.main.async {
                            guard let self else { return }
                            self.dsready = false
                            self.dsattempted = false
                            self.hasOffsets = false
                            self.vfsready = false
                            self.sbxready = false
                            self.rcready = false
                        }
                    }
'''

OLD_RESUME = '''                self.rcLastError = "Background resume failed (\\(result)); retrying."
                self.logmsg("lifecycle foreground: resume failed (\\(result)); scheduling retry")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, self.sceneIsActive, self.dsready,
                          !self.backgroundSuspendInFlight, !self.lifecycleTeardownInFlight else { return }
                    self.sceneResume.grantResume()
                    self.resumeAfterBackground()
                }
                return
'''

NEW_RESUME = '''                // Endorphin: the carrier was closed on background and cannot be
                // reopened in carrier-only mode; tear down so the home button can
                // run the exploit again.
                self.logmsg("lifecycle foreground: carrier resume failed (\\(result)); full reset — tap 激活 again")
                self.rcLastError = nil
                self.wasDsReadyBeforeLifecycle = false
                self.wasRcReadyBeforeLifecycle = false
                self.cleanupQueue.async { [weak self] in
                    ds_fini()
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.dsready = false
                        self.dsattempted = false
                        self.hasOffsets = false
                        self.vfsready = false
                        self.sbxready = false
                        self.rcready = false
                    }
                }
                return
'''

RUN_OLD = """    func run(completion: ((Bool) -> Void)? = nil) {
        guard !dsrunning, !lifecycleTeardownInFlight else {
"""

RUN_NEW = """    func run(completion: ((Bool) -> Void)? = nil) {
        // Endorphin: a live watcher already owns the KRW session; never start a
        // second exploit chain in this process.
        if EndorphinWatcher.ping(0.15) {
            dsstatus = "watcher 守护进程正在持有 KRW；不用在这里重复激活"
            completion?(false)
            return
        }
        guard !dsrunning, !lifecycleTeardownInFlight else {
"""


def main() -> int:
    s = TARGET.read_text()
    if "Endorphin: always close the socket carrier on background" in s:
        missing = []
        if "EndorphinWatcher.ping(0.15)" not in s:
            missing.append("run() watcher guard")
        if "carrier resume failed (\\(rr)); full reset" not in s:
            missing.append("handleSceneBecameActive failure reset")
        if "carrier resume failed (\\(result)); full reset" not in s:
            missing.append("resumeAfterBackground failure reset")
        if missing:
            print("patch_lifecycle: ERROR partial state detected:", ", ".join(missing), file=sys.stderr)
            return 1
        print("patch_lifecycle: already applied (all markers verified)")
        return 0

    errors = []
    if len(SUSPEND_RE.findall(s)) != 1:
        errors.append("suspendForBackground carrier")
    else:
        s, _ = SUSPEND_RE.subn(SUSPEND_NEW, s, count=1)
    if "EndorphinWatcher.ping(0.15)" not in s:
        if s.count(RUN_OLD) == 1:
            s = s.replace(RUN_OLD, RUN_NEW, 1)
        else:
            errors.append("run() watcher guard")
    if s.count(OLD_FAST) == 1:
        s = s.replace(OLD_FAST, NEW_FAST, 1)
    else:
        errors.append("handleSceneBecameActive failure")
    if s.count(OLD_RESUME) == 1:
        s = s.replace(OLD_RESUME, NEW_RESUME, 1)
    else:
        errors.append("resumeAfterBackground failure")

    if errors:
        for err in errors:
            print("patch_lifecycle: ERROR anchor not found or ambiguous:", err, file=sys.stderr)
        return 1

    TARGET.write_text(s)
    print("patch_lifecycle: carrier suspend + resume-failure reset applied")
    return 0


if __name__ == "__main__":
    sys.exit(main())
