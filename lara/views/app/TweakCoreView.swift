//
//  TweakCoreView.swift
//  Endorphin
//
//  TweakCore (ported from nyushagn12/Hvrizxn): .deb package installer on a
//  virtual /var/jb rootfs, registered-tweak list, RemoteCall-based injection
//  into SpringBoard, and the detached watcher daemon controls.
//

import SwiftUI
import UniformTypeIdentifiers

struct TweakCoreView: View {
    @EnvironmentObject private var mgr: laramgr

    @State private var packages: [TCDebPackage] = []
    @State private var tweaks: [[String: Any]] = []
    @State private var debPaths: [String] = []
    @State private var logText: String = ""
    @State private var busy: Bool = false
    @State private var showImporter: Bool = false
    @State private var alertText: String = ""
    @State private var watcherMsg: String = ""

    var body: some View {
        List {
            Section {
                Button("刷新列表") {
                    reload()
                    scanDocuments()
                }
                Button("导入 .deb") {
                    showImporter = true
                }
                .disabled(busy)
                if busy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("处理中…")
                    }
                }
            } header: {
                Label("TweakCore", systemImage: "shippingbox")
            } footer: {
                Text("虚拟 rootfs：\(TCVirtualFS.shared.rootPath)。deb 解包后把 Library/usr 等前缀映射进 var/jb；装好的 tweak 通过 RemoteCall dlopen 注入 SpringBoard。")
                    .font(.caption2)
            }

            if !debPaths.isEmpty {
                Section("待安装的 .deb") {
                    ForEach(debPaths, id: \.self) { p in
                        VStack(alignment: .leading, spacing: 4) {
                            Text((p as NSString).lastPathComponent)
                                .font(.footnote)
                            HStack {
                                Button("检查") {
                                    inspect(p)
                                }
                                .buttonStyle(.bordered)
                                Button("安装") {
                                    install(p)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(busy)
                            }
                        }
                    }
                }
            }

            if !packages.isEmpty {
                Section("已安装 (\(packages.count))") {
                    ForEach(packages, id: \.packageID) { pkg in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pkg.name)
                                .font(.footnote.weight(.semibold))
                            Text("\(pkg.packageID) · \(pkg.version) · \(pkg.architecture)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            if !pkg.packageDescription.isEmpty {
                                Text(pkg.packageDescription)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .swipeActions {
                            Button("卸载", role: .destructive) {
                                uninstall(pkg.packageID)
                            }
                        }
                    }
                }
            }

            if !tweaks.isEmpty {
                Section("已注册 tweak (\(tweaks.count))") {
                    ForEach(Array(tweaks.enumerated()), id: \.offset) { _, entry in
                        let path = entry["path"] as? String ?? ""
                        let enabled = (entry["enabled"] as? Bool) ?? false
                        VStack(alignment: .leading, spacing: 2) {
                            Toggle((path as NSString).lastPathComponent, isOn: Binding(
                                get: { enabled },
                                set: { v in toggleTweak(path, v) }
                            ))
                            Text(path)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Section {
                Button("注入 shim + tweaks 到 SpringBoard") {
                    inject()
                }
                .disabled(busy || !mgr.rcready)
                if !mgr.rcready {
                    Text("需要先在首页激活、初始化 RemoteCall。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Label("注入", systemImage: "syringe")
            }

            Section {
                Button("启动 / 检查 watcher 守护进程") {
                    watcherMsg = "检查中…"
                    DispatchQueue.global(qos: .userInitiated).async {
                        let msg = EndorphinWatcher.ensureRunning()
                        DispatchQueue.main.async { watcherMsg = msg }
                    }
                }
                .disabled(busy)
                if !watcherMsg.isEmpty {
                    Text(watcherMsg)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Label("守护进程（watcher）", systemImage: "bolt.badge.clock")
            } footer: {
                Text("以 --tc-watcher 参数 spawn 一个脱离的自身副本（POSIX_SPAWN_SETSID），它在后台跑完整激活链并监听 127.0.0.1:47211（PING/STATUS/LOGS/INSPECT/INSTALL/INJECT/SHUTDOWN）；App 被杀后 KRW 会话仍留在 watcher 里。")
                    .font(.caption2)
            }

            if !logText.isEmpty {
                Section("日志") {
                    ScrollView {
                        Text(logText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
        .navigationTitle("TweakCore")
        .onAppear {
            reload()
            scanDocuments()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .alert("提示", isPresented: Binding(
            get: { !alertText.isEmpty },
            set: { if !$0 { alertText = "" } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertText)
        }
    }

    // MARK: - Actions

    private func appendLog(_ line: String) {
        logText = logText.isEmpty ? line : logText + "\n" + line
    }

    private func reload() {
        packages = TCDeb.shared.installedPackages()
        tweaks = TCDeb.shared.registeredTweaks()
    }

    private func scanDocuments() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var found: [String] = []
        if let en = FileManager.default.enumerator(at: docs, includingPropertiesForKeys: nil) {
            for case let url as URL in en where url.pathExtension.lowercased() == "deb" {
                found.append(url.path)
            }
        }
        debPaths = found.sorted()
    }

    private func inspect(_ path: String) {
        guard let pkg = TCDeb.shared.tcInspect(path) else {
            alertText = "解析失败：\(TCDeb.shared.lastSimpleError)"
            return
        }
        alertText = "\(pkg.name) \(pkg.version)\nID: \(pkg.packageID)\n架构: \(pkg.architecture)\n\(pkg.packageDescription)"
    }

    private func install(_ path: String) {
        guard !busy else { return }
        busy = true
        appendLog("安装 \(URL(fileURLWithPath: path).lastPathComponent)…")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = TCDeb.shared.tcInstall(path)
            let err = TCDeb.shared.lastSimpleError
            DispatchQueue.main.async {
                busy = false
                appendLog(ok ? "安装成功：\(URL(fileURLWithPath: path).lastPathComponent)" : "安装失败：\(err)")
                reload()
            }
        }
    }

    private func uninstall(_ id: String) {
        let ok = TCDeb.shared.tcUninstall(id)
        appendLog(ok ? "已卸载 \(id)" : "卸载失败：\(TCDeb.shared.lastSimpleError)")
        reload()
    }

    private func toggleTweak(_ path: String, _ enabled: Bool) {
        _ = TCDeb.shared.setTweak(path, enabled: enabled)
        reload()
    }

    private func inject() {
        guard !busy else { return }
        busy = true
        appendLog("注入到 SpringBoard…")
        DispatchQueue.global(qos: .userInitiated).async {
            let msg = TCInjector.shared.injectSpringBoard { line in
                DispatchQueue.main.async { appendLog(line) }
            }
            DispatchQueue.main.async {
                busy = false
                appendLog(msg)
                alertText = msg
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Endorphin/Debs", isDirectory: true)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(url.lastPathComponent)
            try? fm.removeItem(at: dest)
            do {
                try fm.copyItem(at: url, to: dest)
                appendLog("已导入 \(url.lastPathComponent)")
            } catch {
                appendLog("导入失败：\(error.localizedDescription)")
            }
            scanDocuments()
        case .failure(let error):
            appendLog("选择失败：\(error.localizedDescription)")
        }
    }
}
