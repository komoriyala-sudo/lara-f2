//
//  KRWView.swift
//  Endorphin
//
//  Kernel R/W console + system init + RemoteCall + tool shortcuts.
//

import SwiftUI

struct KRWView: View {
    @EnvironmentObject private var mgr: laramgr
    @State private var addressText: String = ""
    @State private var lengthText: String = "32"
    @State private var writeHex: String = ""
    @State private var consoleOutput: String = ""
    @State private var procs: [(pid: UInt32, name: String)] = []
    @State private var showProcs: Bool = false

    var body: some View {
        NavigationStack {
            List {
                exploitSection
                systemSection
                rcSection
                consoleSection
                procsSection
                toolsSection
                actionSection
            }
            .navigationTitle("KRW")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        mgr.showLogs.toggle()
                    } label: {
                        Image(systemName: "terminal")
                    }
                }
            }
        }
    }

    // MARK: - Exploit

    private var exploitSection: some View {
        Section {
            LabeledContent(content: {
                if mgr.dsready {
                    Image(systemName: "checkmark.circle")
                } else if mgr.dsrunning {
                    VStack(alignment: .trailing, spacing: 2) {
                        HStack {
                            Text("\(Int(mgr.dsprogress * 100))%")
                            ProgressView()
                        }
                        if !mgr.dsstatus.isEmpty {
                            Text(mgr.dsstatus)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } else if mgr.dsattempted && mgr.dsfailed {
                    Image(systemName: "xmark.circle")
                }
            }) {
                Button((mgr.dsattempted && mgr.dsfailed) ? "重试 Exploit" : "运行 Exploit") {
                    offsets_init()
                    mgr.profileReady = lara_profile_ready()
                    mgr.run()
                }
                .disabled(mgr.dsready || mgr.dsrunning || isdebugged() || !mgr.profileReady)
            }
            if mgr.dsrunning {
                Button("取消", role: .destructive) {
                    mgr.cancelRun()
                }
            }
            if !mgr.profileReady && !mgr.dsrunning && !mgr.dsready {
                Text("没有可用的签名 profile")
                    .font(.footnote)
                    .foregroundColor(.red)
                Button("刷新签名 Profile") {
                    RemoteProfileUpdater.shared.refreshProfile { _, _ in
                        DispatchQueue.main.async {
                            offsets_init()
                            mgr.profileReady = lara_profile_ready()
                        }
                    }
                }
            }
            if mgr.dsready {
                LabeledContent("kernel_base") {
                    Text(String(format: "0x%llx", mgr.kernbase))
                        .font(.system(.footnote, design: .monospaced))
                }
                LabeledContent("kernel_slide") {
                    Text(String(format: "0x%llx", mgr.kernslide))
                        .font(.system(.footnote, design: .monospaced))
                }
            }
        } header: {
            HeaderLabel(text: "Kernel Read Write", icon: "memorychip")
        } footer: {
            if isdebugged() {
                Text("调试器附加时不可用。")
            }
        }
    }

    // MARK: - System init

    private var systemSection: some View {
        Section {
            LabeledContent(content: {
                if mgr.vfsready && mgr.sbxready {
                    Image(systemName: "checkmark.circle")
                } else if mgr.vfsrunning || mgr.sbxrunning {
                    HStack {
                        Text("运行中")
                        ProgressView()
                    }
                } else if (mgr.vfsattempted && mgr.vfsfailed) || (mgr.sbxattempted && mgr.sbxfailed) {
                    Image(systemName: "xmark.circle")
                }
            }) {
                Button("Initialize System (Hybrid)") {
                    mgr.vfsinit { _ in
                        mgr.sbxescape()
                    }
                }
                .disabled(!mgr.hasOffsets || !mgr.dsready || mgr.vfsrunning || mgr.sbxrunning || (mgr.vfsready && mgr.sbxready))
            }
            Button("Initialize VFS") {
                mgr.vfsinit()
            }
            .disabled(!mgr.hasOffsets || !mgr.dsready || mgr.vfsrunning || mgr.vfsready)
            Button("Escape Sandbox") {
                mgr.sbxescape()
            }
            .disabled(!mgr.hasOffsets || !mgr.dsready || mgr.sbxrunning || mgr.sbxready)
        } header: {
            HeaderLabel(text: "系统初始化", icon: "externaldrive")
        }
    }

    // MARK: - RemoteCall

    private var rcSection: some View {
        Section {
            LabeledContent(content: {
                if mgr.rcready {
                    if mgr.sbProc?.isBroken == true {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                    } else {
                        Image(systemName: "checkmark.circle")
                    }
                } else if mgr.sceneTransitioning || mgr.rcrunning {
                    HStack {
                        Text("运行中")
                        ProgressView()
                    }
                } else if mgr.rcfailed {
                    Image(systemName: "xmark.circle")
                }
            }) {
                Button("Initialize RemoteCall (SpringBoard)") {
                    mgr.rcinit(process: "SpringBoard", migbypass: false) { ok in
                        mgr.logmsg(ok ? "rc init succeeded" : "rc init failed")
                    }
                }
                .disabled(!mgr.dsready || mgr.sceneTransitioning || isdebugged() || mgr.rcrunning || mgr.rcready)
            }
            if mgr.rcready {
                Button("Destroy RemoteCall", role: .destructive) {
                    mgr.rcdestroy()
                }
            }
        } header: {
            HeaderLabel(text: "RemoteCall", icon: "syringe")
        } footer: {
            if let error = mgr.rcLastError ?? mgr.sbProc?.lastError {
                Text("Error: \(String(describing: error))")
                    .foregroundColor(.red)
                    .font(.footnote)
            }
        }
    }

    // MARK: - KRead / KWrite console

    private var consoleSection: some View {
        Section {
            TextField("内核地址 (0x...)", text: $addressText)
                .font(.system(.footnote, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            HStack {
                TextField("长度", text: $lengthText)
                    .font(.system(.footnote, design: .monospaced))
                    .keyboardType(.numberPad)
                    .frame(width: 90)
                Spacer()
                Button("读取") {
                    doKRead()
                }
                .buttonStyle(.bordered)
                .disabled(!mgr.dsready)
            }
            TextField("写入字节 hex (例: 01 02 03 04)", text: $writeHex)
                .font(.system(.footnote, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            HStack {
                Button("写入") {
                    doKWrite()
                }
                .buttonStyle(.bordered)
                .disabled(!mgr.dsready)
                Button("清空") {
                    consoleOutput = ""
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            if !consoleOutput.isEmpty {
                ScrollView {
                    Text(consoleOutput)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 200)
            }
        } header: {
            HeaderLabel(text: "读写控制台", icon: "terminal")
        }
    }

    // MARK: - Process list

    private var procsSection: some View {
        Section {
            Button("刷新进程列表") {
                reloadProcs()
            }
            .disabled(!mgr.dsready)
            if showProcs {
                ForEach(Array(procs.enumerated()), id: \.offset) { _, p in
                    HStack {
                        Text(String(p.pid))
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(p.name)
                            .font(.footnote)
                    }
                }
            }
        } header: {
            HeaderLabel(text: "进程列表", icon: "list.bullet")
        }
    }

    // MARK: - Tools

    private var toolsSection: some View {
        Section {
            NavigationLink("文件管理器") { SantanderView(startPath: "/") }
                .disabled(!mgr.dsready)
            NavigationLink("App Decrypt") { DecryptView() }
                .disabled(!mgr.sbxready)
            NavigationLink("JIT Enabler") { JitView() }
                .disabled(!mgr.sbxready)
            NavigationLink("3 App Bypass") { AppsView() }
                .disabled(!mgr.sbxready)
            NavigationLink("Unblacklist") { WhitelistView() }
                .disabled(!mgr.sbxready)
            NavigationLink("VarClean") { VarCleanView() }
                .disabled(!mgr.sbxready)
            NavigationLink("OTA Updates") { OTAView(mgr: mgr) }
            NavigationLink("Screen Time") { ScreenTimeView(mgr: mgr) }
            NavigationLink("Show Hidden Icons") { ShowHiddenIconsView(mgr: mgr) }
                .disabled(!mgr.sbxready && !mgr.vfsready)
            NavigationLink("Font Overwrite") { FontPicker(mgr: mgr) }
                .disabled(!mgr.vfsready)
        } header: {
            HeaderLabel(text: "工具", icon: "wrench.and.screwdriver")
        }
    }

    // MARK: - Actions

    private var actionSection: some View {
        Section {
            Button("注销 (Respring)") {
                mgr.respring()
            }
            Button("Panic!") {
                mgr.panic()
            }
        } header: {
            HeaderLabel(text: "操作", icon: "power")
        }
    }

    // MARK: - Helpers

    private func doKRead() {
        guard mgr.dsready else {
            consoleOutput = "KRW 未就绪"
            return
        }
        guard let addr = parseHexU64(addressText) else {
            consoleOutput = "地址格式无效"
            return
        }
        let requested = Int(lengthText.trimmingCharacters(in: .whitespaces)) ?? 32
        let count = max(1, min(1024, requested))
        var bytes = [UInt8](repeating: 0, count: count)
        bytes.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress {
                ds_kreadbuf(addr, base, UInt64(count))
            }
        }
        consoleOutput = hexDump(addr: addr, bytes: bytes)
    }

    private func doKWrite() {
        guard mgr.dsready else {
            consoleOutput = "KRW 未就绪"
            return
        }
        guard let addr = parseHexU64(addressText) else {
            consoleOutput = "地址格式无效"
            return
        }
        guard let bytes = parseHexBytes(writeHex), !bytes.isEmpty else {
            consoleOutput = "写入数据格式无效（hex）"
            return
        }
        var data = Data(bytes)
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                ds_kwritebuf(addr, base, UInt64(data.count))
            }
        }
        consoleOutput = String(format: "已写入 %d 字节 @ 0x%llx", data.count, addr)
        mgr.logmsg(consoleOutput)
    }

    private func parseHexU64(_ text: String) -> UInt64? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("0x") { s.removeFirst(2) }
        s = s.replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty else { return nil }
        return UInt64(s, radix: 16)
    }

    private func parseHexBytes(_ text: String) -> [UInt8]? {
        var s = text.lowercased()
        s = s.replacingOccurrences(of: "0x", with: "")
        s = s.replacingOccurrences(of: " ", with: "")
        s = s.replacingOccurrences(of: ",", with: "")
        s = s.replacingOccurrences(of: "\n", with: "")
        guard !s.isEmpty, s.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var idx = s.startIndex
        while idx < s.endIndex {
            let next = s.index(idx, offsetBy: 2)
            guard let b = UInt8(s[idx..<next], radix: 16) else { return nil }
            out.append(b)
            idx = next
        }
        return out
    }

    private func hexDump(addr: UInt64, bytes: [UInt8]) -> String {
        var out = ""
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            out += String(format: "%016llx  %@\n", addr + UInt64(offset), hex)
            offset = end
        }
        return out
    }

    private func reloadProcs() {
        var count: Int32 = 0
        var entries: [(pid: UInt32, name: String)] = []
        if let list = proclist(nil, &count) {
            for i in 0..<Int(count) {
                let e = list[i]
                var nameField = e.name
                let name = withUnsafePointer(to: &nameField) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: 32) { cstr in
                        String(cString: cstr)
                    }
                }
                entries.append((e.pid, name))
            }
            free_proclist(list)
        }
        procs = entries
        showProcs = true
    }
}
