import CoreServices
import Foundation
import LauncherKit

/// Finds files in the home folder by name, using the Spotlight index macOS already keeps.
enum FileSearch {
    struct File: Sendable {
        let path: String
        let changed: Date?
    }

    /// Characters needed before a search is worth running.
    static let minimumLength = 2

    /// macOS leaves these folders out of every search until they're allowed. Looking inside makes it ask, once.
    private static let askForFolders: Void = {
        Task.detached {
            for folder in ["Desktop", "Documents", "Downloads"] {
                _ = try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/" + folder)
            }
        }
    }()

    // Both run off the main thread, since nothing ties them to it.
    static func find(_ query: String, limit: Int) async -> [File] {
        askForFolders
        return search(query, limit: limit)
    }

    /// Files opened in the last month, latest first.
    static func recent(limit: Int) async -> [File] {
        askForFolders
        return run("kMDItemLastUsedDate >= $time.now(-2592000) && kMDItemContentTypeTree != \"public.folder\"") { item, _ in
            MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date ?? .distantPast
        }
        .sorted { $0.rank > $1.rank }.prefix(limit).map(file)
    }

    private static func search(_ query: String, limit: Int) -> [File] {
        // Characters with a meaning in Spotlight's query language.
        let name = query.filter { !"\"\\*'".contains($0) }.trimmingCharacters(in: .whitespaces)
        guard name.count >= minimumLength else { return [] }
        return run("kMDItemFSName == \"*\(name)*\"cd") { _, path in
            // Shallow files with close names first.
            let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            return (Match.score(name, in: file) ?? 0) * 10 - path.split(separator: "/").count
        }
        .sorted { ($0.rank, $1.path) > ($1.rank, $0.path) }.prefix(limit).map(file)
    }

    // From the index too, since reading a file itself can need permission.
    private static func file<Rank>(_ found: (path: String, rank: Rank, item: MDItem)) -> File {
        File(path: found.path, changed: MDItemCopyAttribute(found.item, kMDItemFSContentChangeDate) as? Date)
    }

    private static func run<Rank>(_ text: String, rank: (MDItem, String) -> Rank)
        -> [(path: String, rank: Rank, item: MDItem)] {
        let text = text + " && kMDItemContentTypeTree != \"com.apple.application-bundle\""
        guard let search = MDQueryCreate(nil, text as CFString, nil, nil) else { return [] }
        // Most matches are often in folders skipped below, so this has to be generous.
        MDQuerySetMaxCount(search, 3000)
        MDQuerySetSearchScope(search, [NSHomeDirectory()] as CFArray, 0)
        guard MDQueryExecute(search, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        let library = NSHomeDirectory() + "/Library/"
        return (0..<MDQueryGetResultCount(search)).compactMap { index in autoreleasepool {
            // Typing another letter makes this search pointless.
            guard !Task.isCancelled, let raw = MDQueryGetResultAtIndex(search, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, !path.hasPrefix(library),
                  !path.contains("/node_modules/"), !path.contains("/.") else { return nil }
            return (path, rank(item, path), item)
        } }
    }
}
