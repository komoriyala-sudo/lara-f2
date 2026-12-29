//
//  lara.swift
//  lara
//
//  Created by ruter on 23.03.26.
//
//  Endorphin: six-tab personal build (Home / Cyanide / Sign / KRW / Gestalt / Settings).
//  Upstream lara-f2 CLI autorun hooks were trimmed out of this fork.
//

import SwiftUI
import UniformTypeIdentifiers
import Darwin

enum taboptions {
    case home, cyanide, sign, krw, files, gestalt, settings
}

var weonadebugbuild_pjbweouttahereexclamationmark: Bool = false
var gAutorunMode: Bool = false

@main
struct lara: App {
    @StateObject private var mgr = laramgr.shared
    @StateObject private var iconthememgr = IconThemeManager.shared
    @Environment(\.scenePhase) var scenephase
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepalive: Bool = false
    @AppStorage("showFMInTabs") private var showfmintabs: Bool = true
    @AppStorage("logsdisplaymode") private var logsdisplaymode: logsdisplaymode = .toolbar
    @State private var selectedtab: taboptions = .home

    init() {
        // Detached watcher invocation: run the exploit chain headlessly and
        // serve 127.0.0.1:47211 (see EndorphinWatcher).
        if ProcessInfo.processInfo.arguments.contains("--tc-watcher") {
            EndorphinWatcher.run()
        }

        #if DEBUG
        weonadebugbuild_pjbweouttahereexclamationmark = true
        #endif

        // (document picker swizzle removed: the Swift category crashed on dyld load)

        if keepalive {
            toggleka()
        }

        if !CommandLine.arguments.contains("-lifetest") && !CommandLine.arguments.contains("-sysinit") && !CommandLine.arguments.contains("-sigtermtest") {
            globallogger.capture()
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedtab) {
                EndorphinHomeView()
                    .tabItem {
                        Label("首页", systemImage: "house.fill")
                    }
                    .tag(taboptions.home)

                TweaksView(mgr: mgr)
                    .tabItem {
                        Label("Cyanide", systemImage: "ant.fill")
                    }
                    .tag(taboptions.cyanide)

                SignView()
                    .tabItem {
                        Label("签名", systemImage: "signature")
                    }
                    .tag(taboptions.sign)

                KRWView()
                    .tabItem {
                        Label("KRW", systemImage: "memorychip")
                    }
                    .tag(taboptions.krw)

                FileManagerView()
                    .tabItem {
                        Label("文件", systemImage: "folder.fill")
                    }
                    .tag(taboptions.files)

                GestaltView(mgr: mgr)
                    .tabItem {
                        Label("Gestalt", systemImage: "slider.horizontal.3")
                    }
                    .tag(taboptions.gestalt)

                SettingsView()
                    .tabItem {
                        Label("设置", systemImage: "gearshape.fill")
                    }
                    .tag(taboptions.settings)
            }
            .environmentObject(mgr)
            .overlay {
                if mgr.showrespring {
                    respringview()
                        .brightness(-1.0)
                        .ignoresSafeArea()
                }
            }
            .sheet(isPresented: Binding(
                get: { logsdisplaymode == .toolbar && mgr.showLogs },
                set: { mgr.showLogs = $0 }
            )) {
                LogsView(logger: globallogger)
            }
            .sheet(isPresented: $iconthememgr.showFixupSheet) {
                IconThemeFixupView()
            }
            .onOpenURL { url in
                _ = CyanideHomeURLHandler.handle(url)
            }
            .onAppear {
                gAutorunMode = false
                mgr.sceneIsActive = true
                _ = RemoteProfileUpdater.shared.ensureProfileForStartup()
                offsets_init()
                mgr.profileReady = lara_profile_ready()
                init_offsets()
                iconthememgr.startPendingFixupIfPossible()
                mgr.hasOffsets = emergencyfixfunctiontobereplacedlateronquestionmark()
            }
            .onChange(of: scenephase, perform: handleScenePhase)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                print("[lifecycle] willTerminate")
                fflush(stdout)
                mgr.terminateForLifecycle()
            }
            .onChange(of: mgr.sbxready) { ready in
                if ready {
                    iconthememgr.startPendingFixupIfPossible()
                }
            }
        }
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .inactive:
            print("[lifecycle] scene inactive: suspending RemoteCall/carrier")
            fflush(stdout)
            handlebg("inactive")

        case .background:
            print("[lifecycle] scene background")
            fflush(stdout)
            handlebg("background")
            if !CommandLine.arguments.contains("-lifetest") && !CommandLine.arguments.contains("-sysinit") && !CommandLine.arguments.contains("-sigtermtest") { globallogger.stopcapture() }

        case .active:
            print("[lifecycle] scene active")
            fflush(stdout)
            if !CommandLine.arguments.contains("-lifetest") && !CommandLine.arguments.contains("-sysinit") && !CommandLine.arguments.contains("-sigtermtest") { globallogger.capture() }
            iconthememgr.startPendingFixupIfPossible()
            mgr.handleSceneBecameActive()

        @unknown default:
            break
        }
    }

    private func handlebg(_ reason: String) {
        print("[lifecycle] handlebg start reason=\(reason) dsrunning=\(mgr.dsrunning) dsready=\(mgr.dsready) rcready=\(mgr.rcready) inFlight=\(mgr.lifecycleTeardownInFlight)")
        fflush(stdout)
        var bgTask = UIBackgroundTaskIdentifier.invalid
        bgTask = UIApplication.shared.beginBackgroundTask(
            withName: "lara-lifecycle-suspend", expirationHandler: {
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            })
        mgr.suspendForBackground {
            if bgTask != .invalid {
                UIApplication.shared.endBackgroundTask(bgTask)
                bgTask = .invalid
            }
        }
        print("[lifecycle] handlebg returned")
        fflush(stdout)
    }

    private func endbgtask(_ task: inout UIBackgroundTaskIdentifier) {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

// make strings compatiable with errors
extension String: @retroactive Error {}
