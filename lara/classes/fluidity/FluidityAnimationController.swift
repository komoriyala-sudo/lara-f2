//
//  FluidityAnimationController.swift
//  lara
//
//  Port of Fluidity's live SpringBoard app open/close animation speed tuning
//  (github.com/RomashkaTea/Fluidity, GPL-3.0) reimplemented on lara's
//  existing RemoteCall primitives. No offsets or exploit code are used here.
//

import Foundation
import Combine
import Darwin

nonisolated enum FluidityAnimationSpec {
    // Open-animation response key paths (SBFluidSwitcherAnimationSettings).
    static let openKeys: [String] = [
        "homeGestureCenterRowZoomUpSettings",
        "homeGestureEdgeRowZoomUpSettings",
        "zoomUpSettings",
        "genieFullScreenCenterRowZoomUpSettings",
        "genieFullScreenEdgeRowZoomUpSettings",
        "genieWindowedZoomUpSettings",
        "centerZoomSettings",
        "launchAppFromSwitcherSettings",
        "iconFadeInSettings",
    ]

    // Close-animation response key paths (SBFluidSwitcherAnimationSettings).
    static let closeKeys: [String] = [
        "homeGestureBottomRowZoomDownLayoutSettings",
        "homeGestureBottomRowZoomDownPositionSettings",
        "homeGestureBottomRowZoomDownScaleSettings",
        "homeGestureTopRowZoomDownLayoutSettings",
        "homeGestureTopRowZoomDownPositionSettings",
        "homeGestureTopRowZoomDownScaleSettings",
        "homeGestureSmallWidgetZoomDownLayoutSettings",
        "homeGestureSmallWidgetZoomDownPositionSettings",
        "homeGestureSmallWidgetZoomDownScaleSettings",
        "homeGestureMediumWidgetZoomDownLayoutSettings",
        "homeGestureMediumWidgetZoomDownPositionSettings",
        "homeGestureMediumWidgetZoomDownScaleSettings",
        "homeGestureLargeWidgetZoomDownLayoutSettings",
        "homeGestureLargeWidgetZoomDownPositionSettings",
        "homeGestureLargeWidgetZoomDownScaleSettings",
        "iconZoomDownSettings",
        "switcherToHomeSettings",
        "switcherZoomDownIconFadeOutSettings",
    ]

    // Home screen / wallpaper sync response key paths.
    static let homeSyncKeys: [String] = [
        "homeScreenScaleSettings",
        "homeScreenOpacitySettings",
        "wallpaperScaleSettings",
        "floatingDockIconFadeSettings",
    ]

    static let allKeys: [String] = openKeys + closeKeys + homeSyncKeys

    static func clampSpeed(_ value: Double) -> Double {
        if value.isNaN || value <= 0.0 { return 1.0 }
        if value < 0.15 { return 0.15 }
        if value > 3.0 { return 3.0 }
        return value
    }

    static func speedText(_ value: Double) -> String {
        String(format: "%.17g", locale: Locale(identifier: "en_US_POSIX"), clampSpeed(value))
    }
}

nonisolated enum FluidityOutcome {
    case disabled
    case applied(applied: Int, skipped: Int)
    case reset(restored: Int, skipped: Int)
    case read(found: Int, missing: Int)
    case failed(String)
}

nonisolated struct FluidityOperationResult {
    let outcome: FluidityOutcome
    let logLines: [String]
    let baseline: [String: String]
    let values: [String: String]
}

nonisolated struct FluidityError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

final class FluidityAnimationController: ObservableObject {
    enum Phase {
        case idle
        case reading
        case applying
        case resetting
        case done
        case failed
    }

    private static let baselineDefaultsKey = "fluidityBaselineValues"

    @Published var phase: Phase = .idle
    @Published var running: Bool = false
    @Published var statusText: String = L("Ready.")
    @Published var logText: String = ""
    @Published var currentValues: [String: String] = [:]
    @Published var hasBaseline: Bool = false
    @Published var savedBaselineCount: Int = 0

    init() {
        refreshBaselineState()
    }

    static func clampSpeed(_ value: Double) -> Double {
        FluidityAnimationSpec.clampSpeed(value)
    }

    func refreshBaselineState() {
        let baseline = savedBaseline()
        savedBaselineCount = baseline.count
        hasBaseline = !baseline.isEmpty
    }

    func savedBaseline() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: Self.baselineDefaultsKey) as? [String: String]) ?? [:]
    }

    private func mergeBaseline(_ captured: [String: String]) {
        guard !captured.isEmpty else { return }
        var baseline = savedBaseline()
        var changed = false
        for (key, value) in captured where baseline[key] == nil {
            baseline[key] = value
            changed = true
        }
        if changed {
            UserDefaults.standard.set(baseline, forKey: Self.baselineDefaultsKey)
        }
        refreshBaselineState()
    }

    func clearBaseline() {
        UserDefaults.standard.removeObject(forKey: Self.baselineDefaultsKey)
        refreshBaselineState()
        statusText = L("Saved stock values cleared.")
    }

    func sortedCurrentValues() -> [(key: String, value: String)] {
        currentValues
            .map { (key: $0.key.replacingOccurrences(of: ".response", with: ""), value: $0.value) }
            .sorted { $0.key < $1.key }
    }

    func apply(mgr: laramgr, enabled: Bool, openSpeed: Double, closeSpeed: Double, syncHome: Bool, wallpaperZoom: Bool) {
        guard !running else { return }
        guard mgr.rcready, let proc = mgr.sbProc else {
            phase = .failed
            statusText = L("RemoteCall is not initialized. Initialize SpringBoard RemoteCall first.")
            appendLog(["[!] RemoteCall is not ready for SpringBoard"], mgr: mgr)
            return
        }
        let open = FluidityAnimationSpec.clampSpeed(openSpeed)
        let close = FluidityAnimationSpec.clampSpeed(closeSpeed)
        running = true
        phase = .applying
        statusText = L("Applying settings…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performApply(
                proc: proc,
                enabled: enabled,
                openSpeed: open,
                closeSpeed: close,
                syncHome: syncHome,
                wallpaperZoom: wallpaperZoom
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                self.appendLog(result.logLines, mgr: mgr)
                self.mergeBaseline(result.baseline)
                self.applyOutcome(result.outcome)
            }
        }
    }

    func reset(mgr: laramgr) {
        guard !running else { return }
        guard mgr.rcready, let proc = mgr.sbProc else {
            phase = .failed
            statusText = L("RemoteCall is not initialized. Initialize SpringBoard RemoteCall first.")
            appendLog(["[!] RemoteCall is not ready for SpringBoard"], mgr: mgr)
            return
        }
        let baseline = savedBaseline()
        let wallpaperOn = UserDefaults.standard.bool(forKey: "fluidityWallpaperZoom")
        guard !baseline.isEmpty || wallpaperOn else {
            phase = .failed
            statusText = L("No saved stock values yet. Apply once to capture them, or reboot/respring.")
            appendLog(["[!] reset skipped: no saved stock values"], mgr: mgr)
            return
        }
        running = true
        phase = .resetting
        statusText = L("Restoring stock values…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performReset(proc: proc, baseline: baseline)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                UserDefaults.standard.set(false, forKey: "fluidityWallpaperZoom")
                self.appendLog(result.logLines, mgr: mgr)
                self.applyOutcome(result.outcome)
            }
        }
    }

    func read(mgr: laramgr) {
        guard !running else { return }
        guard mgr.rcready, let proc = mgr.sbProc else {
            phase = .failed
            statusText = L("RemoteCall is not initialized. Initialize SpringBoard RemoteCall first.")
            appendLog(["[!] RemoteCall is not ready for SpringBoard"], mgr: mgr)
            return
        }
        running = true
        phase = .reading
        statusText = L("Reading SpringBoard values…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Self.performRead(proc: proc)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                self.appendLog(result.logLines, mgr: mgr)
                if !result.values.isEmpty {
                    self.currentValues = result.values
                    self.mergeBaseline(result.values)
                }
                self.applyOutcome(result.outcome)
            }
        }
    }

    private func applyOutcome(_ outcome: FluidityOutcome) {
        switch outcome {
        case .disabled:
            phase = .idle
            statusText = L("Disabled — nothing was changed.")
        case .applied(let applied, let skipped):
            phase = .done
            statusText = LF("Applied to SpringBoard (%d updated, %d skipped).", applied, skipped)
        case .reset(let restored, let skipped):
            phase = .done
            statusText = LF("Restored stock values (%d restored, %d skipped).", restored, skipped)
        case .read(let found, let missing):
            phase = .done
            statusText = LF("Read SpringBoard values (%d found, %d missing).", found, missing)
        case .failed(let message):
            phase = .failed
            statusText = LF("Failed: %@", message)
        }
    }

    private func appendLog(_ lines: [String], mgr: laramgr?) {
        guard !lines.isEmpty else { return }
        for line in lines {
            if logText.isEmpty {
                logText = line
            } else {
                logText += "\n" + line
            }
            mgr?.logmsg("(fluidity) \(line)")
        }
    }

    // MARK: - Background operations

    private static func performApply(
        proc: RemoteCall,
        enabled: Bool,
        openSpeed: Double,
        closeSpeed: Double,
        syncHome: Bool,
        wallpaperZoom: Bool
    ) -> FluidityOperationResult {
        var log: [String] = []
        log.append(String(
            format: "requested enabled=%d open=%.2f close=%.2f sync_home=%d wallpaper_zoom=%d",
            enabled ? 1 : 0,
            openSpeed,
            closeSpeed,
            syncHome ? 1 : 0,
            wallpaperZoom ? 1 : 0
        ))
        if !enabled && !wallpaperZoom {
            log.append("SKIP enabled=0")
            return FluidityOperationResult(outcome: .disabled, logLines: log, baseline: [:], values: [:])
        }

        var session: FluidityRemoteSession?
        do {
            let created = try FluidityRemoteSession(proc: proc)
            session = created
            var applied = 0
            var skipped = 0
            var baseline: [String: String] = [:]
            var animSettings: UInt64 = 0
            if enabled {
                let result = try created.apply(
                    openSpeed: openSpeed,
                    closeSpeed: closeSpeed,
                    syncHome: syncHome
                )
                applied = result.applied
                skipped = result.skipped
                baseline = result.baseline
                animSettings = result.animSettings
                log.append(String(
                    format: "ANIM_SPEED PASS enabled=1 open=%.2f close=%.2f sync_home=%d applied=%d skipped=%d anim_settings=0x%016llx",
                    openSpeed,
                    closeSpeed,
                    syncHome ? 1 : 0,
                    result.applied,
                    result.skipped,
                    result.animSettings
                ))
            }
            let wallpaper = try created.applyWallpaperZoom(enabled: wallpaperZoom)
            log.append(String(
                format: "WALLPAPER_ZOOM PASS enabled=%d scale=%.3f anim_settings=0x%016llx",
                wallpaperZoom ? 1 : 0,
                wallpaper.scale,
                wallpaper.animSettings
            ))
            return FluidityOperationResult(
                outcome: .applied(applied: applied, skipped: skipped),
                logLines: log,
                baseline: baseline,
                values: [:]
            )
        } catch let error as FluidityError {
            log.append("failed: \(error.message)")
            appendLastError(proc, to: &log)
            if let session {
                log.append("partial applied=\(session.appliedCount) skipped=\(session.skippedCount) baseline=\(session.capturedBaseline.count)")
            }
            return FluidityOperationResult(
                outcome: .failed(error.message),
                logLines: log,
                baseline: session?.capturedBaseline ?? [:],
                values: [:]
            )
        } catch {
            log.append("failed: \(error.localizedDescription)")
            appendLastError(proc, to: &log)
            return FluidityOperationResult(
                outcome: .failed(error.localizedDescription),
                logLines: log,
                baseline: session?.capturedBaseline ?? [:],
                values: [:]
            )
        }
    }

    private static func performReset(
        proc: RemoteCall,
        baseline: [String: String]
    ) -> FluidityOperationResult {
        var log: [String] = []
        log.append("reset requested keys=\(baseline.count)")
        do {
            let session = try FluidityRemoteSession(proc: proc)
            let result = try session.restore(baseline: baseline)
            _ = try session.applyWallpaperZoom(enabled: false)
            log.append(String(
                format: "ANIM_SPEED RESET restored=%d skipped=%d wallpaper_scale=1.000 anim_settings=0x%016llx",
                result.restored,
                result.skipped,
                result.animSettings
            ))
            return FluidityOperationResult(
                outcome: .reset(restored: result.restored, skipped: result.skipped),
                logLines: log,
                baseline: [:],
                values: [:]
            )
        } catch let error as FluidityError {
            log.append("failed: \(error.message)")
            appendLastError(proc, to: &log)
            return FluidityOperationResult(outcome: .failed(error.message), logLines: log, baseline: [:], values: [:])
        } catch {
            log.append("failed: \(error.localizedDescription)")
            appendLastError(proc, to: &log)
            return FluidityOperationResult(outcome: .failed(error.localizedDescription), logLines: log, baseline: [:], values: [:])
        }
    }

    private static func performRead(proc: RemoteCall) -> FluidityOperationResult {
        var log: [String] = []
        do {
            let session = try FluidityRemoteSession(proc: proc)
            let result = try session.readValues()
            log.append("ANIM_SPEED READ found=\(result.values.count) missing=\(result.missing.count)")
            for baseKey in FluidityAnimationSpec.allKeys {
                let keyPath = baseKey + ".response"
                if let value = result.values[keyPath] {
                    log.append("  \(keyPath) = \(value)")
                } else {
                    log.append("  \(keyPath) = <missing>")
                }
            }
            return FluidityOperationResult(
                outcome: .read(found: result.values.count, missing: result.missing.count),
                logLines: log,
                baseline: result.values,
                values: result.values
            )
        } catch let error as FluidityError {
            log.append("failed: \(error.message)")
            appendLastError(proc, to: &log)
            return FluidityOperationResult(outcome: .failed(error.message), logLines: log, baseline: [:], values: [:])
        } catch {
            log.append("failed: \(error.localizedDescription)")
            appendLastError(proc, to: &log)
            return FluidityOperationResult(outcome: .failed(error.localizedDescription), logLines: log, baseline: [:], values: [:])
        }
    }

    private static func appendLastError(_ proc: RemoteCall, to log: inout [String]) {
        if let last = proc.lastError, !last.isEmpty {
            log.append("lastError: \(last)")
        }
    }
}

// MARK: - Remote ObjC helper built on lara's existing RemoteCall primitives

private nonisolated final class FluidityRemoteSession {
    let proc: RemoteCall
    let stringClass: UInt64
    let decimalClass: UInt64
    let domainClass: UInt64
    let selStringWithUTF8: UInt64
    let selDecimalWithString: UInt64
    let selValueForKey: UInt64
    let selValueForKeyPath: UInt64
    let selSetValueForKey: UInt64
    let selSetValueForKeyPath: UInt64
    let selStringValue: UInt64
    let selDecimalDivide: UInt64
    let selUTF8String: UInt64
    let selRootSettings: UInt64
    let scratch: UInt64
    var capturedBaseline: [String: String] = [:]
    var appliedCount: Int = 0
    var skippedCount: Int = 0

    init(proc: RemoteCall) throws {
        self.proc = proc
        self.stringClass = Self.remoteClass(proc, "NSString")
        self.decimalClass = Self.remoteClass(proc, "NSDecimalNumber")
        self.domainClass = Self.remoteClass(proc, "SBAppSwitcherDomain")
        self.selStringWithUTF8 = Self.remoteSelector(proc, "stringWithUTF8String:")
        self.selDecimalWithString = Self.remoteSelector(proc, "decimalNumberWithString:")
        self.selValueForKey = Self.remoteSelector(proc, "valueForKey:")
        self.selValueForKeyPath = Self.remoteSelector(proc, "valueForKeyPath:")
        self.selSetValueForKey = Self.remoteSelector(proc, "setValue:forKey:")
        self.selSetValueForKeyPath = Self.remoteSelector(proc, "setValue:forKeyPath:")
        self.selStringValue = Self.remoteSelector(proc, "stringValue")
        self.selDecimalDivide = Self.remoteSelector(proc, "decimalNumberByDividingBy:")
        self.selUTF8String = Self.remoteSelector(proc, "UTF8String")
        self.selRootSettings = Self.remoteSelector(proc, "rootSettings")
        self.scratch = Self.remoteMalloc(proc, 256)

        guard stringClass != 0, decimalClass != 0, domainClass != 0 else {
            throw FluidityError("animation speed Foundation/SpringBoard classes were unavailable")
        }
        guard selStringWithUTF8 != 0, selDecimalWithString != 0, selValueForKey != 0,
              selSetValueForKey != 0,
              selValueForKeyPath != 0, selSetValueForKeyPath != 0, selStringValue != 0,
              selDecimalDivide != 0, selUTF8String != 0, selRootSettings != 0 else {
            throw FluidityError("animation speed selectors were unavailable in SpringBoard")
        }
        guard scratch != 0 else {
            throw FluidityError("animation speed target buffer allocation failed")
        }
    }

    deinit {
        Self.remoteFree(proc, scratch)
    }

    static func remoteClass(_ proc: RemoteCall, _ name: String) -> UInt64 {
        name.withCString { remote_getClass(proc, $0) }
    }

    static func remoteSelector(_ proc: RemoteCall, _ name: String) -> UInt64 {
        name.withCString { remote_sel(proc, $0) }
    }

    static func remoteMalloc(_ proc: RemoteCall, _ size: UInt64) -> UInt64 {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "malloc") else { return 0 }
        return "malloc".withCString { cName in
            var args: [UInt64] = [size]
            let ret: UInt = args.withUnsafeMutableBufferPointer { buffer in
                proc.doStable(
                    withTimeout: 5,
                    functionName: UnsafeMutablePointer(mutating: cName),
                    functionPointer: symbol,
                    args: buffer.baseAddress,
                    argCount: 1
                )
            }
            return UInt64(ret)
        }
    }

    static func remoteCall(
        _ proc: RemoteCall,
        _ name: String,
        _ args: [UInt64],
        timeout: Int = 5
    ) -> UInt64 {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, name) else { return 0 }
        let count = UInt(args.count)
        var values = args
        return name.withCString { cName in
            let result: UInt = values.withUnsafeMutableBufferPointer { buffer in
                proc.doStable(
                    withTimeout: Int32(timeout),
                    functionName: UnsafeMutablePointer(mutating: cName),
                    functionPointer: symbol,
                    args: buffer.baseAddress,
                    argCount: count
                )
            }
            return UInt64(result)
        }
    }

    static func remoteFree(_ proc: RemoteCall, _ address: UInt64) {
        guard address != 0 else { return }
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "free") else { return }
        _ = "free".withCString { cName in
            var args: [UInt64] = [address]
            return args.withUnsafeMutableBufferPointer { buffer in
                proc.doStable(
                    withTimeout: 5,
                    functionName: UnsafeMutablePointer(mutating: cName),
                    functionPointer: symbol,
                    args: buffer.baseAddress,
                    argCount: 1
                )
            }
        }
    }

    func makeNSString(_ text: String) throws -> UInt64 {
        proc[scratch].setString(text)
        let object = remote_msg(proc, stringClass, selStringWithUTF8, scratch, 0, 0, 0)
        guard object != 0 else {
            throw FluidityError("NSString creation failed for \(text)")
        }
        return object
    }

    func makeDecimalNumber(_ text: String) throws -> UInt64 {
        let stringObject = try makeNSString(text)
        let decimal = remote_msg(proc, decimalClass, selDecimalWithString, stringObject, 0, 0, 0)
        guard decimal != 0 else {
            throw FluidityError("NSDecimalNumber creation failed for \(text)")
        }
        return decimal
    }

    func readRemoteString(_ stringObject: UInt64) -> String? {
        guard stringObject != 0 else { return nil }
        let utf8 = remote_msg(proc, stringObject, selUTF8String, 0, 0, 0, 0)
        guard utf8 != 0 else { return nil }
        return proc[utf8].string()
    }

    func animationSettings() throws -> UInt64 {
        let rootSettings = remote_msg(proc, domainClass, selRootSettings, 0, 0, 0, 0)
        guard rootSettings != 0 else {
            throw FluidityError("SBAppSwitcherDomain rootSettings was nil")
        }
        let key = try makeNSString("animationSettings")
        let settings = remote_msg(proc, rootSettings, selValueForKey, key, 0, 0, 0)
        guard settings != 0 else {
            throw FluidityError("SpringBoard animationSettings was nil")
        }
        return settings
    }

    @discardableResult
    func applyWallpaperZoom(enabled: Bool) throws -> (scale: Double, animSettings: UInt64) {
        let scale = enabled ? 1.2 : 1.0
        let scaleText = String(format: "%.3f", scale)
        let settings = try animationSettings()
        let key = try makeNSString("wallpaperScaleInApplication")
        let scaleNumber = try makeDecimalNumber(scaleText)
        _ = remote_msg(proc, settings, selSetValueForKey, scaleNumber, key, 0, 0)

        let readback = remote_msg(proc, settings, selValueForKey, key, 0, 0, 0)
        let readbackString = readback != 0
            ? remote_msg(proc, readback, selStringValue, 0, 0, 0, 0)
            : 0
        guard let readbackText = readRemoteString(readbackString),
              let readbackValue = Double(readbackText),
              abs(readbackValue - scale) < 0.0001 else {
            throw FluidityError("wallpaperScaleInApplication did not retain \(scaleText)")
        }

        let targetClass = Self.remoteClass(proc, "SBFullScreenToHomeIconZoomSwitcherModifier")
        let targetClass2 = Self.remoteClass(proc, "SBHomeScreenZoomSwitcherModifier")
        let sourceClass = Self.remoteClass(proc, "_SBFullScreenAppFloorSwitcherModifier")
        let selector = Self.remoteSelector(proc, "wallpaperScale")
        guard selector != 0 else {
            throw FluidityError("wallpaperScale selector was unavailable")
        }
        let targets = [targetClass, targetClass2].filter { $0 != 0 }
        guard !targets.isEmpty else {
            throw FluidityError("wallpaper zoom modifier classes were unavailable")
        }

        var sourceMethod = sourceClass != 0
            ? Self.remoteCall(proc, "class_getInstanceMethod", [sourceClass, selector])
            : 0
        if sourceMethod == 0 {
            let superClass = Self.remoteCall(proc, "class_getSuperclass", [targets[0]])
            if superClass != 0 {
                sourceMethod = Self.remoteCall(proc, "class_getInstanceMethod", [superClass, selector])
            }
        }
        guard sourceMethod != 0 else {
            throw FluidityError("no wallpaperScale implementation was available to copy")
        }
        let sourceImp = Self.remoteCall(proc, "method_getImplementation", [sourceMethod])
        let sourceTypes = Self.remoteCall(proc, "method_getTypeEncoding", [sourceMethod])
        guard sourceImp != 0, sourceTypes != 0 else {
            throw FluidityError("wallpaperScale method metadata was unavailable")
        }

        for target in targets {
            let oldImp = Self.remoteCall(proc, "class_replaceMethod", [target, selector, sourceImp, sourceTypes])
            let installed = Self.remoteCall(proc, "class_getInstanceMethod", [target, selector])
            let installedImp = installed != 0
                ? Self.remoteCall(proc, "method_getImplementation", [installed])
                : 0
            guard installedImp == sourceImp else {
                throw FluidityError("wallpaperScale method replacement did not verify for 0x\(String(target, radix: 16))")
            }
            _ = oldImp
        }
        return (scale, settings)
    }

    func apply(
        openSpeed: Double,
        closeSpeed: Double,
        syncHome: Bool
    ) throws -> (applied: Int, skipped: Int, baseline: [String: String], animSettings: UInt64) {
        let open = FluidityAnimationSpec.clampSpeed(openSpeed)
        let close = FluidityAnimationSpec.clampSpeed(closeSpeed)
        let home = (open + close) * 0.5

        let openDecimal = try makeDecimalNumber(FluidityAnimationSpec.speedText(open))
        let closeDecimal = try makeDecimalNumber(FluidityAnimationSpec.speedText(close))
        let homeDecimal = try makeDecimalNumber(FluidityAnimationSpec.speedText(home))
        let settings = try animationSettings()

        let groups: [(keys: [String], speedDecimal: UInt64, enabled: Bool)] = [
            (FluidityAnimationSpec.openKeys, openDecimal, true),
            (FluidityAnimationSpec.closeKeys, closeDecimal, true),
            (FluidityAnimationSpec.homeSyncKeys, homeDecimal, syncHome),
        ]

        for group in groups {
            if !group.enabled {
                skippedCount += group.keys.count
                continue
            }
            for baseKey in group.keys {
                let keyPath = baseKey + ".response"
                let keyObject = try makeNSString(keyPath)
                let original = remote_msg(proc, settings, selValueForKeyPath, keyObject, 0, 0, 0)
                if original == 0 {
                    skippedCount += 1
                    continue
                }
                let originalString = remote_msg(proc, original, selStringValue, 0, 0, 0, 0)
                guard originalString != 0 else {
                    throw FluidityError("stringValue failed for \(keyPath)")
                }
                if let text = readRemoteString(originalString), !text.isEmpty {
                    capturedBaseline[keyPath] = text
                }
                let originalDecimal = remote_msg(proc, decimalClass, selDecimalWithString, originalString, 0, 0, 0)
                guard originalDecimal != 0 else {
                    throw FluidityError("NSDecimalNumber creation failed for \(keyPath)")
                }
                let divided = remote_msg(proc, originalDecimal, selDecimalDivide, group.speedDecimal, 0, 0, 0)
                guard divided != 0 else {
                    throw FluidityError("animation speed update failed for \(keyPath)")
                }
                _ = remote_msg(proc, settings, selSetValueForKeyPath, divided, keyObject, 0, 0)
                appliedCount += 1
            }
        }
        return (appliedCount, skippedCount, capturedBaseline, settings)
    }

    func restore(
        baseline: [String: String]
    ) throws -> (restored: Int, skipped: Int, animSettings: UInt64) {
        let settings = try animationSettings()
        var restored = 0
        var skipped = 0
        for baseKey in FluidityAnimationSpec.allKeys {
            let keyPath = baseKey + ".response"
            guard let originalText = baseline[keyPath], !originalText.isEmpty else {
                skipped += 1
                continue
            }
            let keyObject = try makeNSString(keyPath)
            let originalDecimal = try makeDecimalNumber(originalText)
            _ = remote_msg(proc, settings, selSetValueForKeyPath, originalDecimal, keyObject, 0, 0)
            restored += 1
        }
        return (restored, skipped, settings)
    }

    func readValues() throws -> (values: [String: String], missing: [String]) {
        let settings = try animationSettings()
        var values: [String: String] = [:]
        var missing: [String] = []
        for baseKey in FluidityAnimationSpec.allKeys {
            let keyPath = baseKey + ".response"
            let keyObject = try makeNSString(keyPath)
            let original = remote_msg(proc, settings, selValueForKeyPath, keyObject, 0, 0, 0)
            if original == 0 {
                missing.append(keyPath)
                continue
            }
            let originalString = remote_msg(proc, original, selStringValue, 0, 0, 0, 0)
            if originalString == 0 {
                missing.append(keyPath)
                continue
            }
            if let text = readRemoteString(originalString) {
                values[keyPath] = text
            } else {
                missing.append(keyPath)
            }
        }
        return (values, missing)
    }
}
