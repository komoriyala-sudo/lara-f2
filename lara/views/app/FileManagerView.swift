//
//  FileManagerView.swift
//  Endorphin
//
//  WQ Files-style file manager page: files (browse / go to path / favorites /
//  recent), apps (data containers), cleaner (cache scan + clean).
//  Also offers a one-tap download of the FilzaJailed27 (Filza 5.0.1 injected) IPA.
//

import SwiftUI
import Foundation

struct FMPath: Hashable {
    let path: String
}

struct FileManagerView: View {
    @EnvironmentObject private var mgr: laramgr

    @State private var section: Int = 0
    @State private var navPath: [FMPath] = []
    @State private var pathField: String = ""
    @State private var goError: String = ""

    @AppStorage("fm.recent") private var recentRaw: String = ""
    @AppStorage("fm.favs") private var favRaw: String = ""

    @State private var apps: [AppEntry] = []
    @State private var loadingApps: Bool = false
    @State private var appMsg: String = ""

    @State private var cacheEntries: [CacheEntry] = []
    @State private var cacheScanning: Bool = false
    @State private var cacheSelected: Set<String> = []
    @State private var cacheMsg: String = ""

    @State private var filzaDownloading: Bool = false
    @State private var filzaStatus: String = ""

    struct AppEntry: Identifiable, Hashable {
        let id: String
        let name: String
        let dataPath: String
        let bundlePath: String
    }

    struct CacheEntry: Identifiable, Hashable {
        let id: String
        let name: String
        let path: String
        let size: Int64
    }

    private var recent: [String] {
        recentRaw.isEmpty ? [] : recentRaw.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    private var favs: [String] {
        favRaw.isEmpty ? [] : favRaw.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    private var quickLocations: [(name: String, path: String)] {
        [
            ("应用数据 (App Data)", "/private/var/mobile/Containers/Data/Application"),
            ("应用包 (App Bundles)", "/private/var/containers/Bundle/Application"),
            ("App Groups", "/private/var/mobile/Containers/Shared/AppGroup"),
            ("内部守护进程", "/private/var/mobile/Containers/Data/InternalDaemon"),
            ("媒体 (Media)", "/private/var/mobile/Media"),
            ("Library", "/private/var/mobile/Library"),
            ("系统组 (SystemGroup)", "/private/var/containers/Shared/SystemGroup"),
            ("MobileGestalt 缓存", "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"),
            ("配置描述文件", "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles"),
            ("Crash Logs", "/private/var/mobile/Library/Logs/CrashReporter")
        ]
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            VStack(spacing: 0) {
                Picker("", selection: $section) {
                    Text("文件").tag(0)
                    Text("应用").tag(1)
                    Text("清理").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Group {
                    switch section {
                    case 0:
                        filesTab
                    case 1:
                        appsTab
                    default:
                        cleanerTab
                    }
                }
            }
            .navigationTitle("文件管理器")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        mgr.showLogs.toggle()
                    } label: {
                        Image(systemName: "terminal")
                    }
                }
            }
            .navigationDestination(for: FMPath.self) { target in
                FileBrowserPage(path: target.path)
            }
        }
    }

    // MARK: - Files tab

    private var filesTab: some View {
        List {
            Section("前往路径") {
                HStack(spacing: 8) {
                    TextField("/private/var/mobile/...", text: $pathField)
                        .font(.system(.footnote, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("打开") {
                        goTo(pathField)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        toggleFav(pathField)
                    } label: {
                        Image(systemName: favs.contains(normPath(pathField)) ? "star.fill" : "star")
                    }
                    .buttonStyle(.bordered)
                }
                if !goError.isEmpty {
                    Text(goError)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }

            Section("快捷位置") {
                ForEach(quickLocations, id: \.path) { loc in
                    NavigationLink(value: FMPath(path: loc.path)) {
                        Label(loc.name, systemImage: "folder")
                    }
                }
            }

            Section {
                Button {
                    downloadFilzaInjected()
                } label: {
                    HStack(spacing: 8) {
                        if filzaDownloading {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(filzaDownloading ? "下载中…" : "下载 FilzaJailed27.ipa")
                    }
                }
                .disabled(filzaDownloading)
                if !filzaStatus.isEmpty {
                    Text(filzaStatus)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Label("Filza 注入版 5.0.1（FilzaJailed27）", systemImage: "folder.badge.gearshape")
            } footer: {
                Text("34306/FilzaJailed27 v3.8 · iOS 27.0–27.2.1 · A13–A20 Pro · Filza 5.0.1 + 沙盒逃逸注入（未签名）。下载后自动设为「签名」页的 IPA，去签名安装。")
                    .font(.caption2)
            }

            if !favs.isEmpty {
                Section("收藏") {
                    ForEach(favs, id: \.self) { p in
                        NavigationLink(value: FMPath(path: p)) {
                            Label(p == "/" ? "/" : (p as NSString).lastPathComponent, systemImage: "star.fill")
                        }
                    }
                    .onDelete { idx in
                        var list = favs
                        list.remove(atOffsets: idx)
                        favRaw = list.joined(separator: "\n")
                    }
                }
            }

            if !recent.isEmpty {
                Section {
                    ForEach(recent, id: \.self) { p in
                        NavigationLink(value: FMPath(path: p)) {
                            Text(p)
                                .font(.system(.caption, design: .monospaced))
                                .lineLimit(1)
                        }
                    }
                    .onDelete { idx in
                        var list = recent
                        list.remove(atOffsets: idx)
                        recentRaw = list.joined(separator: "\n")
                    }
                    Button("清空最近", role: .destructive) {
                        recentRaw = ""
                    }
                } header: {
                    Text("最近")
                }
            }
        }
    }

    // MARK: - Apps tab

    private var appsTab: some View {
        List {
            Section {
                Button("刷新应用列表") {
                    loadApps()
                }
                .disabled(loadingApps)
                if loadingApps {
                    HStack {
                        ProgressView()
                        Text("读取应用列表…")
                    }
                }
                if !appMsg.isEmpty {
                    Text(appMsg)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                ForEach(apps) { app in
                    NavigationLink(value: FMPath(path: app.dataPath)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                            Text(app.id)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(app.dataPath)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            } header: {
                Text("应用数据")
            } footer: {
                Text("需要 KRW + 沙盒逃逸（Initialize System）。")
            }
        }
    }

    // MARK: - Cleaner tab

    private var cleanerTab: some View {
        List {
            Section {
                Button("扫描缓存") {
                    scanCache()
                }
                .disabled(cacheScanning)
                if cacheScanning {
                    HStack {
                        ProgressView()
                        Text("扫描中…")
                    }
                }
                if !cacheMsg.isEmpty {
                    Text(cacheMsg)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("缓存清理")
            } footer: {
                Text("统计每个 App 的 Library/Caches 与 tmp；清理前会再次确认。")
            }

            if !cacheEntries.isEmpty {
                Section {
                    ForEach(cacheEntries) { e in
                        Button {
                            toggleCache(e.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: cacheSelected.contains(e.id) ? "checkmark.circle.fill" : "circle")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.name)
                                        .foregroundColor(.primary)
                                    Text(e.path)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(byteStr(e.size))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    Button("清理选中 (\(cacheSelected.count))", role: .destructive) {
                        cleanSelected()
                    }
                    .disabled(cacheSelected.isEmpty)
                }
            }
        }
    }

    // MARK: - Helpers

    private func downloadFilzaInjected() {
        guard !filzaDownloading else { return }
        filzaDownloading = true
        filzaStatus = "下载 FilzaJailed27.ipa…"
        guard let url = URL(string: "https://github.com/34306/FilzaJailed27/releases/download/3.8/FilzaJailed27.ipa") else {
            filzaStatus = "URL 无效"
            filzaDownloading = false
            return
        }
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Endorphin/IPA", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let dest = dir.appendingPathComponent("FilzaJailed27.ipa")
        URLSession.shared.downloadTask(with: url) { tmp, _, err in
            var newStatus = ""
            var ok = false
            if let tmp = tmp {
                do {
                    try? fm.removeItem(at: dest)
                    try fm.moveItem(at: tmp, to: dest)
                    newStatus = "已下载到 Documents/Endorphin/IPA/FilzaJailed27.ipa，并已设为「签名」页的 IPA"
                    ok = true
                } catch {
                    newStatus = "保存失败：\(error.localizedDescription)"
                }
            } else {
                newStatus = "下载失败：\(err?.localizedDescription ?? "未知错误")"
            }
            DispatchQueue.main.async {
                filzaStatus = newStatus
                filzaDownloading = false
                if ok {
                    UserDefaults.standard.set(dest.path, forKey: "sign.ipaPath")
                }
            }
        }.resume()
    }

    private func normPath(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        return s.hasPrefix("/") ? s : "/" + s
    }

    private func goTo(_ raw: String) {
        let p = normPath(raw)
        guard !p.isEmpty else {
            goError = "请输入路径"
            return
        }
        goError = ""
        addRecent(p)
        navPath.append(FMPath(path: p))
    }

    private func addRecent(_ p: String) {
        var list = recent.filter { $0 != p }
        list.insert(p, at: 0)
        if list.count > 20 { list = Array(list.prefix(20)) }
        recentRaw = list.joined(separator: "\n")
    }

    private func toggleFav(_ raw: String) {
        let p = normPath(raw)
        guard !p.isEmpty else { return }
        var list = favs
        if let i = list.firstIndex(of: p) {
            list.remove(at: i)
        } else {
            list.insert(p, at: 0)
        }
        favRaw = list.joined(separator: "\n")
    }

    private func loadApps() {
        guard !loadingApps else { return }
        loadingApps = true
        appMsg = ""
        let list = laramgr.shared.getAppList()
        var entries: [AppEntry] = []
        if let list = list {
            for (bid, info) in list {
                let name = !info.displayName.isEmpty ? info.displayName : (!info.bundleName.isEmpty ? info.bundleName : bid)
                let data = info.dataFolder.isEmpty ? "" : "/private/var/mobile/Containers/Data/Application/" + info.dataFolder
                let bundle = info.bundleFolder.isEmpty ? "" : "/private/var/containers/Bundle/Application/" + info.bundleFolder
                entries.append(AppEntry(id: bid, name: name, dataPath: data, bundlePath: bundle))
            }
        }
        entries.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        apps = entries
        loadingApps = false
        if entries.isEmpty {
            appMsg = "读取失败：需要先完成 KRW + 沙盒逃逸（Initialize System）。"
        }
    }

    private func scanCache() {
        guard !cacheScanning else { return }
        if apps.isEmpty {
            loadApps()
        }
        cacheScanning = true
        cacheMsg = ""
        cacheSelected = []
        let appList = apps
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [CacheEntry] = []
            for app in appList where !app.dataPath.isEmpty {
                for rel in ["Library/Caches", "tmp"] {
                    let path = app.dataPath + "/" + rel
                    let size = dirSize(path)
                    if size > 0 {
                        found.append(CacheEntry(id: path, name: app.name + " · " + rel, path: path, size: size))
                    }
                }
            }
            found.sort { $0.size > $1.size }
            DispatchQueue.main.async {
                cacheEntries = found
                cacheScanning = false
                if found.isEmpty {
                    cacheMsg = "没有可清理的缓存（或需要先完成沙盒逃逸）。"
                }
            }
        }
    }

    private func dirSize(_ path: String) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: path) else { return 0 }
        var total: Int64 = 0
        while let rel = enumerator.nextObject() as? String {
            let full = path + "/" + rel
            if let attrs = try? fm.attributesOfItem(atPath: full),
               let type = attrs[.type] as? FileAttributeType,
               type == .typeRegular,
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    private func toggleCache(_ id: String) {
        if cacheSelected.contains(id) {
            cacheSelected.remove(id)
        } else {
            cacheSelected.insert(id)
        }
    }

    private func cleanSelected() {
        let targets = cacheEntries.filter { cacheSelected.contains($0.id) }.map { $0.path }
        guard !targets.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            for path in targets {
                if let items = try? fm.contentsOfDirectory(atPath: path) {
                    for item in items {
                        try? fm.removeItem(atPath: path + "/" + item)
                    }
                }
            }
            DispatchQueue.main.async {
                cacheMsg = "已清理 \(targets.count) 个缓存目录"
                scanCache()
            }
        }
    }

    private func byteStr(_ n: Int64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: n)
    }
}

// MARK: - File browser wrapper (reuses lara's santander directory/file views)

struct FileBrowserPage: View {
    @StateObject private var nav: santandernav
    private let readsbx: Bool
    private let writevfs: Bool

    init(path: String) {
        let mgr = laramgr.shared
        let granted = WQAccessBridge.grantPath(path)
        _nav = StateObject(wrappedValue: santandernav(root: santanderitem(path: path, isdir: true)))
        readsbx = mgr.sbxready || granted
        writevfs = mgr.vfsready
    }

    var body: some View {
        santanderdirview(item: nav.root, readsbx: readsbx, writevfs: writevfs)
            .environmentObject(nav)
            .navigationTitle(nav.root.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: santanderitem.self) { item in
                if item.isdir {
                    santanderdirview(item: item, readsbx: readsbx, writevfs: writevfs)
                        .environmentObject(nav)
                        .navigationTitle(item.name)
                        .navigationBarTitleDisplayMode(.inline)
                } else {
                    santanderfileview(item: item, readsbx: readsbx, writevfs: writevfs)
                }
            }
    }
}
