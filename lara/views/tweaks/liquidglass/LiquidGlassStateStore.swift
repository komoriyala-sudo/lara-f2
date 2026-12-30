//
//  LiquidGlassStateStore.swift
//  Prometheus
//
//  Persists the Liquid Glass toggle selection separately from the
//  .GlobalPreferences write, so the root screen can replay it later.
//

import Foundation

enum LiquidGlassStateStore {
    static let defaultsKey = "liquidGlassSavedState"
    static let configuredKey = "liquidGlassStateConfigured"

    static let keys: [String] = [
        "com.apple.SwiftUI.DisableSolarium",
        "SolariumForceFallback",
        "SBDisableSpecularEverywhereUsingLSSAssertion",
        "SBDisableSpecularEverywhere",
        "SolariumDisableOuterRefraction",
        "SolariumAllowHDR",
        "SBExcludeAllClearGlassShadows",
        "SBExcludeSearchShadow",
        "com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck",
        "com.apple.SwiftUI.IgnoreSolariumOptOut",
        "com.apple.SwiftUI.IgnoreSolariumHardwareCheck",
        "UISolariumForceFallback",
        "SBDisallowGlassTime",
        "SBDisableGlassDock",
        "SBDisallowGlassButtons",
        "SBDisallowGlassLockScreen",
    ]

    static func save(_ dict: NSDictionary) {
        var saved: [String: Any] = [:]
        for key in keys {
            if let value = dict[key] {
                saved[key] = value
            }
        }
        let defaults = UserDefaults.standard
        defaults.set(saved, forKey: defaultsKey)
        defaults.set(true, forKey: configuredKey)
    }

    static func applySavedState(to dict: NSMutableDictionary) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: configuredKey),
              let saved = defaults.dictionary(forKey: defaultsKey) else {
            return
        }
        for key in keys {
            if let value = saved[key] {
                dict[key] = value
            } else {
                dict.removeObject(forKey: key)
            }
        }
    }

    static func clear() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: defaultsKey)
        defaults.removeObject(forKey: configuredKey)
    }

    static func isConfigured() -> Bool {
        UserDefaults.standard.bool(forKey: configuredKey)
    }

    static func applySaved(mgr: laramgr) -> (ok: Bool, message: String) {
        guard isConfigured() else { return (true, "") }

        let path = PrefDomain.globalPreferences.path
        do {
            let dict = try NSMutableDictionary(contentsOf: URL(fileURLWithPath: path), error: ())
            applySavedState(to: dict)
            let data = try verifyPlist(dict, targetPath: path)
            PreferenceStore.shared.flushPreferencesDaemon(for: .globalPreferences)
            let result = mgr.lara_overwritefile(target: path, data: data)
            guard result.ok else {
                return (false, LF("Liquid Glass write failed: %@", result.message))
            }
            PreferenceStore.shared.flushPreferencesDaemon(for: .globalPreferences)
            lara_flush_cfprefsd()
            return (true, L("Liquid Glass keys applied."))
        } catch {
            return (false, LF("Liquid Glass write failed: %@", String(describing: error)))
        }
    }
}
