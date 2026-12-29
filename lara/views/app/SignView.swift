//
//  SignView.swift
//  Endorphin
//
//  LCSign-style on-device signing page: import your own enterprise p12 +
//  mobileprovision, import an IPA, tweak name/bundle id, sign, export.
//

import SwiftUI
import UniformTypeIdentifiers
import Security

struct SignView: View {
    @EnvironmentObject private var mgr: laramgr

    // Certificate store
    @AppStorage("sign.p12Path") private var p12Path: String = ""
    @AppStorage("sign.provisionPath") private var provisionPath: String = ""
    @AppStorage("sign.certSummary") private var certSummary: String = ""
    @AppStorage("sign.teamId") private var teamId: String = ""
    @AppStorage("sign.password") private var password: String = ""

    // Project
    @AppStorage("sign.ipaPath") private var ipaPath: String = ""
    @AppStorage("sign.bundleId") private var bundleId: String = ""
    @AppStorage("sign.displayName") private var displayName: String = ""
    @AppStorage("sign.removeWatch") private var removeWatch: Bool = true

    @State private var showP12Picker = false
    @State private var showProfilePicker = false
    @State private var showIPAPicker = false
    @State private var signLog: String = ""
    @State private var isSigning = false

    private var docsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var certDir: URL {
        docsDir.appendingPathComponent("Endorphin/Certs", isDirectory: true)
    }
    private var ipaDir: URL {
        docsDir.appendingPathComponent("Endorphin/IPA", isDirectory: true)
    }

    var body: some View {
        NavigationStack {
            List {
                certSection
                projectSection
                signSection
                if !signLog.isEmpty {
                    Section("日志") {
                        ScrollView {
                            Text(signLog)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 200)
                    }
                }
            }
            .navigationTitle("签名")
            .onAppear {
                ensureDirectories()
            }
            .fileImporter(isPresented: $showP12Picker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                handlePick(result, destName: "cert.p12") { path in
                    p12Path = path
                    certSummary = ""
                    teamId = ""
                    appendLog("已导入 p12：\(URL(fileURLWithPath: path).lastPathComponent)\n输入密码后点「校验证书」")
                }
            }
            .fileImporter(isPresented: $showProfilePicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                handlePick(result, destName: "profile.mobileprovision") { path in
                    provisionPath = path
                    appendLog("已导入描述文件：\(URL(fileURLWithPath: path).lastPathComponent)")
                }
            }
            .fileImporter(isPresented: $showIPAPicker, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                handlePick(result, destName: "input.ipa") { path in
                    ipaPath = path
                    appendLog("已选择 IPA：\(URL(fileURLWithPath: path).lastPathComponent)")
                }
            }
        }
    }

    // MARK: - Sections

    private var certSection: some View {
        Section {
            HStack {
                Text("P12 证书")
                Spacer()
                Text(p12Path.isEmpty ? "未导入" : URL(fileURLWithPath: p12Path).lastPathComponent)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            HStack {
                Text("描述文件")
                Spacer()
                Text(provisionPath.isEmpty ? "未导入" : URL(fileURLWithPath: provisionPath).lastPathComponent)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            SecureField("p12 密码", text: $password)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("导入 P12 证书") {
                showP12Picker = true
            }
            Button("导入 mobileprovision") {
                showProfilePicker = true
            }
            Button("校验证书") {
                verifyCertificate()
            }
            .disabled(p12Path.isEmpty)
            if !certSummary.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(certSummary)
                        .font(.footnote)
                    if !teamId.isEmpty {
                        Text("Team ID: \(teamId)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
            }
        } header: {
            HeaderLabel(text: "证书库（企业证书 / 个人证书）", icon: "key.fill")
        } footer: {
            Text("导入你自己的 p12 与描述文件；签名时使用它们对 IPA 重签。若描述文件带 App Group，worse_query 才能使用。")
                .font(.caption2)
        }
    }

    private var projectSection: some View {
        Section {
            HStack {
                Text("IPA 文件")
                Spacer()
                Text(ipaPath.isEmpty ? "未选择" : URL(fileURLWithPath: ipaPath).lastPathComponent)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Button("选择 IPA") {
                showIPAPicker = true
            }
            TextField("显示名称（可留空）", text: $displayName)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField("Bundle ID（可留空，跟随描述文件）", text: $bundleId)
                .font(.system(.footnote, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Toggle("移除 Watch 组件", isOn: $removeWatch)
        } header: {
            HeaderLabel(text: "IPA 项目", icon: "doc.badge.plus")
        }
    }

    private var signSection: some View {
        Section {
            Button {
                startSign()
            } label: {
                HStack {
                    if isSigning {
                        ProgressView()
                    }
                    Text(isSigning ? "签名中…" : "签名")
                }
            }
            .disabled(isSigning || p12Path.isEmpty || provisionPath.isEmpty || ipaPath.isEmpty)
            if !p12Path.isEmpty && !provisionPath.isEmpty && !ipaPath.isEmpty {
                Text("导出路径：Documents/Endorphin/Output/")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        } header: {
            HeaderLabel(text: "签名", icon: "signature")
        }
    }

    // MARK: - Actions

    private func ensureDirectories() {
        let fm = FileManager.default
        for url in [certDir, ipaDir, docsDir.appendingPathComponent("Endorphin/Output", isDirectory: true)] {
            if !fm.fileExists(atPath: url.path) {
                try? fm.createDirectory(at: url, withIntermediateDirectories: true)
            }
        }
    }

    private func appendLog(_ line: String) {
        if signLog.isEmpty {
            signLog = line
        } else {
            signLog += "\n" + line
        }
    }

    private func handlePick(_ result: Result<[URL], Error>, destName: String, onDone: @escaping (String) -> Void) {
        ensureDirectories()
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let dest = certDir.appendingPathComponent(destName)
            if destName == "input.ipa" {
                let ipaDest = ipaDir.appendingPathComponent(destName)
                do {
                    try? FileManager.default.removeItem(at: ipaDest)
                    try FileManager.default.copyItem(at: url, to: ipaDest)
                    onDone(ipaDest.path)
                } catch {
                    appendLog("导入失败：\(error.localizedDescription)")
                }
            } else {
                do {
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.copyItem(at: url, to: dest)
                    onDone(dest.path)
                } catch {
                    appendLog("导入失败：\(error.localizedDescription)")
                }
            }
        case .failure(let error):
            appendLog("选择失败：\(error.localizedDescription)")
        }
    }

    private func verifyCertificate() {
        guard !p12Path.isEmpty, FileManager.default.fileExists(atPath: p12Path) else {
            appendLog("读取 p12 失败")
            return
        }
        guard !provisionPath.isEmpty, FileManager.default.fileExists(atPath: provisionPath) else {
            certSummary = "请先导入 mobileprovision 描述文件"
            appendLog(certSummary)
            return
        }
        // Validate with zsign's OpenSSL code. iOS SecPKCS12Import returns
        // errSecDecode (-26275) for p12 files generated by OpenSSL 3 (PBES2/AES),
        // even when the password is correct, while zsign signs with them fine.
        let p12 = p12Path
        let prov = provisionPath
        let pwd = password
        DispatchQueue.global(qos: .userInitiated).async {
            var cn: NSString?
            var team: NSString?
            var appId: NSString?
            let err = ZSignBridge.inspectCertificate(p12,
                                                     password: pwd,
                                                     provisionPath: prov,
                                                     cn: &cn,
                                                     teamId: &team,
                                                     appId: &appId)
            DispatchQueue.main.async {
                if let err = err {
                    certSummary = "证书解析失败：\(err)"
                    appendLog(certSummary)
                    return
                }
                certSummary = "CN: \(cn as String? ?? "")"
                if let team = team as String?, !team.isEmpty {
                    teamId = team
                }
                var line = "证书有效：\(certSummary)"
                if let appId = appId as String?, !appId.isEmpty {
                    line += "\nApp ID: \(appId)"
                }
                appendLog(line)
            }
        }
    }

    private func startSign() {
        guard !isSigning else { return }
        ensureDirectories()
        isSigning = true
        appendLog("开始签名…")
        let input = ipaPath
        let output = docsDir.appendingPathComponent("Endorphin/Output/signed.ipa").path
        let p12 = p12Path
        let prov = provisionPath
        let pwd = password
        let bid = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        let dname = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let rw = removeWatch
        DispatchQueue.global(qos: .userInitiated).async {
            let err = ZSignBridge.signIPA(input,
                                          outputPath: output,
                                          p12Path: p12,
                                          password: pwd,
                                          provisionPath: prov,
                                          bundleId: bid.isEmpty ? nil : bid,
                                          bundleVersion: nil,
                                          displayName: dname.isEmpty ? nil : dname,
                                          removeWatch: rw)
            DispatchQueue.main.async {
                isSigning = false
                if let err = err {
                    appendLog("签名失败：\(err)")
                } else {
                    appendLog("签名成功：\(output)")
                }
            }
        }
    }
}
