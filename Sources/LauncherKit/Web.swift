import Foundation

public enum WebAddress {
    /// Endings people type without https://. Others, such as main.py, are more likely file names.
    private static let endings: Set<String> = [
        "com", "org", "net", "io", "dev", "app", "in", "ai", "co", "uk", "us", "me", "edu", "gov", "info", "xyz", "gg",
        "tv", "eu", "de", "fr", "es", "it", "nl", "ch", "se", "no", "jp", "kr", "cn", "au", "nz", "ca", "br", "sg", "ae",
        "tech", "site", "online", "store", "blog", "cloud", "page", "design", "news", "wiki", "live",
    ]

    public static func url(from text: String) -> URL? {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            guard let url = URL(string: text), url.host()?.isEmpty == false else { return nil }
            return url
        }
        if text.wholeMatch(of: /localhost(:\d+)?(\/.*)?/) != nil { return URL(string: "http://" + text) }
        guard let match = text.wholeMatch(of: /((?:[a-zA-Z0-9-]+\.)+([a-zA-Z]+))(?::\d+)?(?:[\/?#].*)?/),
              endings.contains(match.2.lowercased()) else { return nil }
        return URL(string: "https://" + text)
    }
}

public struct SearchSite: Sendable {
    public let name: String
    /// Typed first to search only this site, as in "yt lofi".
    public let keyword: String
    private let address: String

    public static let all = [
        SearchSite(name: "Google", keyword: "g", address: "https://www.google.com/search?q="),
        SearchSite(name: "YouTube", keyword: "yt", address: "https://www.youtube.com/results?search_query="),
        SearchSite(name: "GitHub", keyword: "gh", address: "https://github.com/search?q="),
        SearchSite(name: "Wikipedia", keyword: "w", address: "https://en.wikipedia.org/w/index.php?search="),
        SearchSite(name: "Google Maps", keyword: "maps", address: "https://www.google.com/maps/search/?api=1&query="),
    ]

    /// The site's front page.
    public var home: URL? { URL(string: address).flatMap { URL(string: "https://\($0.host() ?? "")") } }

    public func url(for query: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return query.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: address + $0) }
    }

    /// Splits "yt lofi beats" into YouTube and "lofi beats".
    public static func match(_ text: String) -> (site: SearchSite, query: String)? {
        let parts = text.split(separator: " ", maxSplits: 1)
        guard parts.count == 2, let site = all.first(where: { $0.keyword == parts[0].lowercased() }) else { return nil }
        return (site, String(parts[1]))
    }
}
