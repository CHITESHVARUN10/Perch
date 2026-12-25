import AppKit

/// Installed apps, and how often each is opened from the launcher.
@MainActor
final class AppIndex {
    struct App: Sendable {
        let name: String
        let path: String
    }

    private(set) var apps: [App] = []
    private var lastScan = Date.distantPast
    private var opens: [String: Int]

    init() { opens = UserDefaults.standard.dictionary(forKey: "appOpens") as? [String: Int] ?? [:] }

    /// Scans in the background, at most once a minute. `then` runs if the list changed.
    func refresh(then: @escaping () -> Void = {}) {
        guard lastScan.timeIntervalSinceNow < -60 else { return }
        lastScan = Date()
        Task {
            let found = await Task.detached(priority: .userInitiated) { Self.scan() }.value
            guard found.map(\.path) != apps.map(\.path) else { return }
            apps = found
            then()
        }
    }

    func opens(of app: App) -> Int { opens[app.path] ?? 0 }

    func open(_ app: App) {
        opens[app.path, default: 0] += 1
        UserDefaults.standard.set(opens, forKey: "appOpens")
        NSWorkspace.shared.openApplication(at: URL(filePath: app.path), configuration: .init()) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in
                let alert = NSAlert()
                alert.messageText = "Couldn't open \(app.name)"
                alert.informativeText = message
                NSApp.activate()
                alert.runModal()
            }
        }
    }

    private nonisolated static func scan() -> [App] {
        let folders = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications",
                       "/System/Library/CoreServices/Applications"]
        var paths = ["/System/Library/CoreServices/Finder.app", "/System/Cryptexes/App/System/Applications/Safari.app"]
        for folder in folders { collect(in: folder, depth: 0, into: &paths) }
        var seen = Set<String>()
        let apps = paths.compactMap { path -> App? in
            // macOS keeps some of its own apps, such as Safari, in two places.
            let file = (path as NSString).lastPathComponent
            let isSystem = path.hasPrefix("/System/") || file == "Safari.app"
            let isNew = seen.insert(isSystem ? file : path).inserted
            guard isNew, FileManager.default.fileExists(atPath: path) else { return nil }
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return App(name: name, path: path)
        }
        // Siri and Siri AI both call themselves "Siri", so fall back to file names.
        let counts = Dictionary(grouping: apps, by: \.name).mapValues(\.count)
        return apps.map { app in
            guard counts[app.name, default: 0] > 1 else { return app }
            return App(name: ((app.path as NSString).lastPathComponent as NSString).deletingPathExtension, path: app.path)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private nonisolated static func collect(in folder: String, depth: Int, into paths: inout [String]) {
        for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !item.hasPrefix(".") {
            let path = folder + "/" + item
            if item.hasSuffix(".app") {
                paths.append(path)
            } else if depth < 2 {
                var isFolder: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
                    collect(in: path, depth: depth + 1, into: &paths)
                }
            }
        }
    }
}
