//
//  SavedConfigStore.swift
//  Prometheus
//
//  Records the latest successful file overwrites made through
//  laramgr.lara_overwritefile so the root screen can replay them after a
//  respring or reboot.
//

import Foundation

struct SavedConfigEntry: Codable {
    let file: String
    let size: Int
    let savedAt: Date
}

struct SavedConfigApplyResult {
    let ok: Bool
    let succeeded: Int
    let failed: Int
    let skipped: Int
    let failures: [String]
    let message: String
}

final class SavedConfigStore {
    static let shared = SavedConfigStore()

    private let fm = FileManager.default
    private let queue = DispatchQueue(label: "com.romashkatea.prometheus.savedconfig")
    private let maxFileSize = 64 * 1024 * 1024
    private let maxTotalSize = 512 * 1024 * 1024

    private var manifest: [String: SavedConfigEntry] = [:]
    private var loaded = false
    private var applying = false

    private var rootURL: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("SavedConfig", isDirectory: true)
    }

    private var filesURL: URL {
        rootURL.appendingPathComponent("Files", isDirectory: true)
    }

    private var manifestURL: URL {
        rootURL.appendingPathComponent("manifest.json")
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        try? fm.createDirectory(at: filesURL, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: manifestURL),
           let decoded = try? JSONDecoder().decode([String: SavedConfigEntry].self, from: data) {
            manifest = decoded
        }
    }

    private func saveManifest() {
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    private func shouldRecord(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.isEmpty else { return false }

        let home = NSHomeDirectory()
        var blocked = [home]
        if home.hasPrefix("/private/var") {
            blocked.append(String(home.dropFirst("/private".count)))
        } else if home.hasPrefix("/var") {
            blocked.append("/private" + home)
        }
        for prefix in blocked where path.hasPrefix(prefix) {
            return false
        }

        if path.contains("/Containers/Data/Application/") { return false }
        if path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") ||
           path.hasPrefix("/var/tmp/") || path.hasPrefix("/private/var/tmp/") ||
           path.hasPrefix("/var/folders/") || path.hasPrefix("/private/var/folders/") {
            return false
        }
        if path.hasPrefix("/dev/") || path.hasPrefix("/proc/") { return false }
        return true
    }

    func record(target: String, data: Data) {
        guard shouldRecord(target), data.count <= maxFileSize else { return }
        queue.sync {
            loadIfNeeded()
            if applying { return }
            if data.isEmpty && manifest[target] == nil { return }

            let old = manifest[target]
            let name = UUID().uuidString + ".dat"
            let fileURL = filesURL.appendingPathComponent(name)
            do {
                try data.write(to: fileURL, options: .atomic)
            } catch {
                return
            }

            manifest[target] = SavedConfigEntry(file: name, size: data.count, savedAt: Date())
            if let old {
                try? fm.removeItem(at: filesURL.appendingPathComponent(old.file))
            }
            pruneIfNeeded()
            saveManifest()
        }
    }

    private func pruneIfNeeded() {
        var total = manifest.values.reduce(0) { $0 + $1.size }
        guard total > maxTotalSize else { return }
        let ordered = manifest.sorted { $0.value.savedAt < $1.value.savedAt }
        for (path, entry) in ordered {
            if total <= maxTotalSize { break }
            try? fm.removeItem(at: filesURL.appendingPathComponent(entry.file))
            manifest.removeValue(forKey: path)
            total -= entry.size
        }
    }

    var savedCount: Int {
        queue.sync {
            loadIfNeeded()
            return manifest.count
        }
    }

    func apply(mgr: laramgr) -> SavedConfigApplyResult {
        var snapshot: [(path: String, entry: SavedConfigEntry)] = []
        queue.sync {
            loadIfNeeded()
            applying = true
            snapshot = manifest.map { (path: $0.key, entry: $0.value) }.sorted { $0.path < $1.path }
        }
        defer {
            queue.sync { applying = false }
        }

        if snapshot.isEmpty {
            return SavedConfigApplyResult(
                ok: false, succeeded: 0, failed: 0, skipped: 0, failures: [],
                message: L("No saved file configuration yet.")
            )
        }

        var succeeded = 0
        var failed = 0
        var skipped = 0
        var failures: [String] = []

        for item in snapshot {
            let fileURL = filesURL.appendingPathComponent(item.entry.file)
            guard let data = try? Data(contentsOf: fileURL), data.count == item.entry.size else {
                skipped += 1
                continue
            }
            let result = mgr.lara_overwritefile(target: item.path, data: data, fallback_vfs: true)
            if result.ok {
                succeeded += 1
            } else {
                failed += 1
                failures.append(item.path)
            }
        }

        lara_flush_cfprefsd()

        let message: String
        if failed == 0 && skipped == 0 {
            message = LF("Applied %d saved file changes.", succeeded)
        } else {
            message = LF("Applied %d saved file changes, %d failed, %d missing.", succeeded, failed, skipped)
        }
        return SavedConfigApplyResult(
            ok: failed == 0 && skipped == 0,
            succeeded: succeeded,
            failed: failed,
            skipped: skipped,
            failures: failures,
            message: message
        )
    }
}
