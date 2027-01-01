import Foundation
import ZIPFoundation

/// "Everything for debugging": one zip the wearer can save anywhere (Files, iCloud Drive, AirDrop) when the
/// phone cannot be plugged into a Mac. Holds the whole database as a `.noopbak` (the same verified file a
/// backup writes, so it restores too), every app setting, the strap log, what Apple Health holds and what
/// NOOP wrote to it, and a summary of the app and device.
///
/// Nothing is sent anywhere: the share sheet's destination is the wearer's choice. API keys are not in
/// it (they live in the Keychain, not in settings), and any setting whose name looks like a secret is
/// replaced by "<redacted>" in case one ever lands there.
@MainActor
enum DebugExport {

    /// Lines from Apple Health (write status, the last 30 days of workouts from every source). Set by the
    /// iOS Health bridge; nil on platforms without Health.
    static var healthLines: (() async -> [String])?

    enum Outcome { case shared, failure(String) }

    static func run(repo: Repository) async -> Outcome {
        let stamp = FileExport.timestamp()
        let dir = NoopScratch.file("noop-debug-\(stamp)")
        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        catch { return .failure(error.localizedDescription) }
        defer { try? fm.removeItem(at: dir) }

        let backup = dir.appendingPathComponent("database.noopbak")
        if case .failure(let message) = await DataBackup.writeBackup(checkpoint: { await repo.checkpointForBackup() },
                                                                     to: backup) {
            return .failure(message)
        }
        var texts: [(String, String)] = []
        texts.append(("info.txt", await infoText(repo: repo)))
        texts.append(("settings.json", settingsJSON()))
        let extra = await DebugDataDiagnostics.dynamicLines(repo: repo)
        texts.append(("strap-log.txt", LiveState.scheduledExportText(extraHeaderLines: extra)))
        if let healthLines { texts.append(("apple-health.txt", (await healthLines()).joined(separator: "\n"))) }

        let zipURL = NoopScratch.file("noop-debug-\(stamp).zip")
        try? fm.removeItem(at: zipURL)
        do {
            try await Task.detached(priority: .userInitiated) {
                let archive = try Archive(url: zipURL, accessMode: .create)
                for (name, text) in texts {
                    let data = Data(text.utf8)
                    try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count),
                                         compressionMethod: .deflate) { pos, size in
                        data.subdata(in: Int(pos)..<min(Int(pos) + size, data.count))
                    }
                }
                // Already compressed: stored as is, read from disk rather than held in memory.
                try archive.addEntry(with: backup.lastPathComponent, relativeTo: dir, compressionMethod: .none)
            }.value
        } catch {
            return .failure(error.localizedDescription)
        }
        FileExport.exportFile(at: zipURL)
        return .shared
    }

    /// Every setting in the app's own domain, sorted, with secret-looking names redacted. Values that are
    /// not plain JSON (dates, blobs) are written as their description.
    static func settingsJSON(_ dict: [String: Any] = UserDefaults.standard.persistentDomain(
        forName: Bundle.main.bundleIdentifier ?? "") ?? [:]) -> String {
        var out: [String: Any] = [:]
        for (key, value) in dict {
            let k = key.lowercased()
            if ["apikey", "api_key", "token", "secret", "password"].contains(where: k.contains) {
                out[key] = "<redacted>"
            } else if JSONSerialization.isValidJSONObject([value]) {
                out[key] = value
            } else if let data = value as? Data, let s = String(data: data, encoding: .utf8) {
                out[key] = s
            } else {
                out[key] = String(describing: value)
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    private static func infoText(repo: Repository) async -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let pi = ProcessInfo.processInfo
        var lines = [
            "Yoop \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))",
            "OS \(pi.operatingSystemVersionString)",
            "Exported \(Date().formatted(.iso8601)) | time zone \(TimeZone.current.identifier) | locale \(Locale.current.identifier)",
            "Active strap: \(repo.activeDeviceDisplayName() ?? "none")",
        ]
        if let path = try? StorePaths.defaultDatabasePath(),
           let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64 {
            lines.append("Database \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))")
        }
        let days = repo.days
        lines.append("Days loaded: \(days.count), newest \(days.last?.day ?? "-"), oldest \(days.first?.day ?? "-")")
        return lines.joined(separator: "\n")
    }
}
