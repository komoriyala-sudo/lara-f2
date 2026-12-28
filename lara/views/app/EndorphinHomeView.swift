//
//  EndorphinHomeView.swift
//  Endorphin
//
//  Dopamine-style home screen: one big activation button, status chips,
//  live log tail. Drives the exploit chain: KRW -> VFS -> SBX -> RemoteCall.
//

import SwiftUI
import Darwin

private func endorphinSysctl(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return "?" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "?" }
    return String(cString: buf)
}

struct EndorphinHomeView: View {
    @EnvironmentObject private var mgr: laramgr
    @ObservedObject private var logger = globallogger
    @State private var stageNote: String = ""
    @State private var fetchingProfile: Bool = false
    @State private var chainRunning: Bool = false

    private var progress: Double {
        if mgr.dsrunning { return max(0.03, min(1.0, mgr.dsprogress)) }
        if mgr.dsready { return 1.0 }
        return 0.0
    }

    private var bigIcon: String {
        if mgr.dsrunning { return "hourglass" }
        if chainRunning { return "gearshape.2.fill" }
        if mgr.dsready { return "checkmark.shield.fill" }
        return "bolt.fill"
    }

    private var bigTitle: String {
        if mgr.dsrunning { return "\(Int(mgr.dsprogress * 100))%" }
        if chainRunning { return "初始化…" }
        if mgr.dsready { return "已激活" }
        return "激活"
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.04, blue: 0.16), Color.black],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    header
                    statusRow
                    bigButton
                    statusText
                    logTail
                    footerButtons
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.circle.fill")
                    .foregroundColor(.purple)
                    .font(.system(size: 26, weight: .bold))
                Text("Endorphin")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
            }
            Text("\(endorphinSysctl("hw.machine"))  ·  iOS \(endorphinSysctl("kern.osversion"))")
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            statusChip("KRW", mgr.dsready)
            statusChip("VFS", mgr.vfsready)
            statusChip("SBX", mgr.sbxready)
            statusChip("RC", mgr.rcready)
        }
    }

    private func statusChip(_ title: String, _ on: Bool) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(on ? Color.green.opacity(0.22) : Color.white.opacity(0.07)))
            .foregroundColor(on ? Color.green : Color.white.opacity(0.45))
            .overlay(Capsule().stroke(on ? Color.green.opacity(0.5) : Color.white.opacity(0.12), lineWidth: 1))
    }

    private var bigButton: some View {
        Button(action: handleTap) {
            ZStack {
                Circle().fill(Color.white.opacity(0.05))
                Circle().stroke(Color.white.opacity(0.10), lineWidth: 12)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(colors: [Color.purple, Color.pink, Color.orange, Color.purple], center: .center),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.25), value: progress)
                VStack(spacing: 8) {
                    Image(systemName: bigIcon)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(.white)
                    Text(bigTitle)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                }
            }
            .frame(width: 210, height: 210)
            .shadow(color: Color.purple.opacity(mgr.dsready ? 0.55 : 0.25), radius: 26)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var statusText: some View {
        VStack(spacing: 4) {
            Text(stageNote.isEmpty ? (mgr.dsrunning ? mgr.dsstatus : "") : stageNote)
                .font(.footnote.weight(.medium))
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)
            if mgr.dsrunning && !mgr.dsstatus.isEmpty && !stageNote.isEmpty {
                Text(mgr.dsstatus)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 34)
    }

    private var logTail: some View {
        let tail = logger.logs.suffix(14).joined(separator: "\n")
        return ScrollView {
            Text(tail.isEmpty ? "(日志)" : tail)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.72))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(height: 150)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var footerButtons: some View {
        HStack(spacing: 10) {
            Button {
                mgr.respring()
            } label: {
                Label("注销", systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                    .foregroundColor(.white.opacity(0.85))
            }
            .buttonStyle(.plain)

            Button {
                mgr.showLogs.toggle()
            } label: {
                Label("日志", systemImage: "terminal")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
                    .foregroundColor(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
        }
    }

    private func handleTap() {
        if mgr.dsrunning {
            mgr.cancelRun()
            return
        }
        if mgr.dsready {
            if !mgr.vfsready || !mgr.sbxready || !mgr.rcready {
                chainRunning = true
                runChainFromSystemInit()
            }
            return
        }
        if !mgr.profileReady {
            guard !fetchingProfile else { return }
            fetchingProfile = true
            stageNote = "获取签名 profile…"
            RemoteProfileUpdater.shared.refreshProfile { _, status in
                DispatchQueue.main.async {
                    offsets_init()
                    mgr.profileReady = lara_profile_ready()
                    fetchingProfile = false
                    if mgr.profileReady {
                        startExploit()
                    } else {
                        stageNote = "没有可用的签名 profile：\(status)"
                    }
                }
            }
            return
        }
        startExploit()
    }

    private func startExploit() {
        stageNote = "运行 ANE KRW…"
        offsets_init()
        mgr.profileReady = lara_profile_ready()
        mgr.run { success in
            if success {
                chainRunning = true
                runChainFromSystemInit()
            } else {
                chainRunning = false
                stageNote = mgr.dsstatus
            }
        }
    }

    private func runChainFromSystemInit() {
        guard mgr.dsready else {
            chainRunning = false
            return
        }
        if !mgr.vfsready {
            stageNote = "初始化 VFS…"
            mgr.vfsinit { ok in
                if ok {
                    runChainFromSandbox()
                } else {
                    chainRunning = false
                    stageNote = "VFS 初始化失败"
                }
            }
        } else {
            runChainFromSandbox()
        }
    }

    private func runChainFromSandbox() {
        if !mgr.sbxready {
            stageNote = "沙盒逃逸…"
            mgr.sbxescape { ok in
                if ok {
                    runChainFromRemoteCall()
                } else {
                    chainRunning = false
                    stageNote = "沙盒逃逸失败"
                }
            }
        } else {
            runChainFromRemoteCall()
        }
    }

    private func runChainFromRemoteCall() {
        if mgr.rcready {
            chainRunning = false
            stageNote = "全部就绪"
            return
        }
        stageNote = "初始化 RemoteCall…"
        mgr.rcinit(process: "SpringBoard", migbypass: false) { ok in
            chainRunning = false
            stageNote = ok ? "全部就绪" : "RemoteCall 未就绪（可在 KRW 页重试）"
        }
    }
}
