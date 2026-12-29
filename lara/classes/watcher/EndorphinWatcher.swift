//
//  EndorphinWatcher.swift
//  Endorphin
//
//  Detached watcher daemon, ported from nyushagn12/Hvrizxn (GPL-3.0).
//  The app spawns a copy of itself as `lara --tc-watcher` with
//  POSIX_SPAWN_SETSID; that copy runs the exploit chain headlessly and serves
//  a tiny line protocol on 127.0.0.1:47211 so installs / injections keep
//  working after the UI app is closed.
//

import Foundation
import Darwin

enum EndorphinWatcher {
    static let port: UInt16 = 47211

    private static var logLines: [String] = []
    private static let logLock = NSLock()
    private static var bootstrapped = false
    private static var serverStarted = false
    private static var activityToken: NSObjectProtocol?

    // MARK: - Daemon entry (called from lara.init when --tc-watcher is passed)

    static func run() -> Never {
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Endorphin watcher KRW")
        DispatchQueue.main.async {
            bootstrap()
        }
        RunLoop.main.run()
        exit(0)
    }

    private static func writeHeartbeat(_ note: String) {
        let dir = TCVirtualFS.shared.rootPath + "/Runtime"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let line = "\(Int(Date().timeIntervalSince1970)) \(note)"
        try? line.write(toFile: dir + "/watcher.heartbeat", atomically: true, encoding: .utf8)
    }

    private static func appendLog(_ line: String) {
        logLock.lock()
        logLines.append("[\(Int(Date().timeIntervalSince1970))] \(line)")
        if logLines.count > 400 { logLines.removeFirst(logLines.count - 400) }
        logLock.unlock()
    }

    private static func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true
        let mgr = laramgr.shared

        offsets_init()
        _ = RemoteProfileUpdater.shared.ensureProfileForStartup()
        mgr.profileReady = lara_profile_ready()
        init_offsets()
        mgr.hasOffsets = emergencyfixfunctiontobereplacedlateronquestionmark()
        appendLog("bootstrap: profileReady=\(mgr.profileReady)")
        writeHeartbeat("bootstrap")

        guard mgr.profileReady else {
            appendLog("no signed profile for this device/build")
            startServer()
            return
        }

        mgr.run { ok in
            appendLog("exploit ok=\(ok)")
            guard ok else {
                startServer()
                return
            }
            mgr.vfsinit { vok in
                appendLog("vfs ok=\(vok)")
                mgr.sbxescape { sok in
                    appendLog("sbx ok=\(sok)")
                    mgr.rcinit(process: "SpringBoard", migbypass: false) { rok in
                        appendLog("rc ok=\(rok)")
                        startServer()
                    }
                }
            }
        }
    }

    // MARK: - Server

    private static func makeAddr() -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        return addr
    }

    private static func startServer() {
        if serverStarted { return }
        serverStarted = true
        DispatchQueue.global(qos: .userInitiated).async {
            let listener = socket(AF_INET, SOCK_STREAM, 0)
            guard listener >= 0 else {
                appendLog("socket() failed errno=\(errno)")
                return
            }
            var on: Int32 = 1
            setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &on,
                       socklen_t(MemoryLayout<Int32>.size))
            var addr = makeAddr()
            let brc: Int32 = withUnsafePointer(to: &addr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    bind(listener, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard brc == 0 else {
                appendLog("bind failed errno=\(errno)")
                close(listener)
                return
            }
            guard listen(listener, 4) == 0 else {
                appendLog("listen failed errno=\(errno)")
                close(listener)
                return
            }
            appendLog("watcher listening on 127.0.0.1:\(port)")
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 { continue }
                handleClient(client)
            }
        }
    }

    private static func handleClient(_ fd: Int32) {
        defer { close(fd) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv,
                   socklen_t(MemoryLayout<timeval>.size))
        var buf = [UInt8](repeating: 0, count: 1024)
        let n = recv(fd, &buf, buf.count - 1, 0)
        guard n > 0 else { return }
        let cmd = String(decoding: buf[0..<n], as: UTF8.self)
        let reply = dispatch(cmd)
        writeHeartbeat(cmd.trimmingCharacters(in: .whitespacesAndNewlines))
        let data = Array(reply.utf8)
        _ = data.withUnsafeBytes { send(fd, $0.baseAddress, data.count, 0) }
    }

    private static func dispatch(_ raw: String) -> String {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cmd == "PING" { return "PONG" }
        if cmd == "STATUS" {
            let m = laramgr.shared
            return "OK ds=\(m.dsready) vfs=\(m.vfsready) sbx=\(m.sbxready) rc=\(m.rcready) root=\(TCVirtualFS.shared.rootPath)"
        }
        if cmd == "LOGS" {
            logLock.lock()
            let s = logLines.suffix(80).joined(separator: "\n")
            logLock.unlock()
            return s.isEmpty ? "(empty)" : s
        }
        if cmd.hasPrefix("INSPECT ") {
            let path = String(cmd.dropFirst(8)).trimmingCharacters(in: .whitespaces)
            guard let pkg = TCDeb.shared.tcInspect(path) else {
                return "ERR \(TCDeb.shared.lastSimpleError)"
            }
            return "OK \(pkg.packageID) \(pkg.name) \(pkg.version) \(pkg.architecture)"
        }
        if cmd.hasPrefix("INSTALL ") {
            let path = String(cmd.dropFirst(8)).trimmingCharacters(in: .whitespaces)
            let ok = TCDeb.shared.tcInstall(path)
            if !ok { return "ERR \(TCDeb.shared.lastSimpleError)" }
            let inj = TCInjector.shared.injectSpringBoard { line in appendLog(line) }
            return "OK installed; \(inj)"
        }
        if cmd == "INJECT" {
            return TCInjector.shared.injectSpringBoard { line in appendLog(line) }
        }
        if cmd == "SHUTDOWN" {
            appendLog("shutdown requested")
            exit(0)
        }
        return "ERR unknown command"
    }

    // MARK: - Client

    private static func sendCommand(_ cmd: String, timeout: TimeInterval = 0.6) -> String? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: Int(timeout),
                         tv_usec: Int32((timeout - Double(Int(timeout))) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv,
                   socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv,
                   socklen_t(MemoryLayout<timeval>.size))
        var addr = makeAddr()
        let rc: Int32 = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else { return nil }
        let payload = Array((cmd + "\n").utf8)
        _ = payload.withUnsafeBytes { send(fd, $0.baseAddress, payload.count, 0) }
        var out = ""
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            out += String(decoding: buf[0..<n], as: UTF8.self)
        }
        return out
    }

    static func ping(_ timeout: TimeInterval = 0.6) -> Bool {
        return sendCommand("PING", timeout: timeout)?.contains("PONG") == true
    }

    static func status() -> String {
        return sendCommand("STATUS") ?? "(watcher 无响应)"
    }

    static func ensureRunning() -> String {
        if ping() { return "watcher 已在运行 · \(status())" }
        if laramgr.shared.dsready {
            return "主 App 已激活（自己持有 KRW）——两个进程不能同时跑激活链，先注销/重启 App 再启动 watcher"
        }

        var pathBuf = [CChar](repeating: 0, count: Int(PATH_MAX))
        var size = UInt32(pathBuf.count)
        _NSGetExecutablePath(&pathBuf, &size)
        let exePath = String(cString: pathBuf)

        var pid: pid_t = 0
        var attr = posix_spawnattr_t()
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))

        var argv: [UnsafeMutablePointer<CChar>?] = [
            strdup(exePath),
            strdup("--tc-watcher"),
            nil
        ]
        let envStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
        var envp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
        envp.append(nil)

        let rc = posix_spawn(&pid, exePath, nil, &attr, &argv, &envp)
        posix_spawnattr_destroy(&attr)
        for p in argv { if let p { free(p) } }
        for p in envp { if let p { free(p) } }
        guard rc == 0 else { return "spawn 失败 rc=\(rc)" }

        for _ in 0..<40 {
            usleep(150_000)
            if ping() { return "watcher 已启动 pid=\(pid) · \(status())" }
        }
        return "watcher 已 spawn (pid=\(pid))，但还没响应（首次要跑激活链，稍等再点一次）"
    }
}
