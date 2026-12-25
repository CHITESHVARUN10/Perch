import Foundation
import Testing
@testable import LauncherKit

@Test func calculations() {
    let sums: [(String, Double)] = [
        ("2+2", 4), ("2 + 3 * 4", 14), ("(12 + 8) × 3", 60), ("10 / 4", 2.5), ("2^10", 1024), ("2^3^2", 512),
        ("-2^2", -4), ("2^-1", 0.5), ("5x3", 15), ("1,250 * 2", 2500), ("20% of 500", 100), ("500 + 10%", 550),
        ("500 - 10%", 450), ("50%", 0.5), ("200 * 10%", 20), ("sqrt(16) + 1", 5), ("√9", 3), ("2 * pi", 2 * .pi),
        ("7 - 10", -3), ("10 - 2 - 3", 5), ("(5)%", 0.05), ("100 + (10%)", 100.1),
    ]
    for (text, expected) in sums {
        let result = Calculator.evaluate(text)
        #expect(result.map { abs($0 - expected) < 1e-9 } == true, "\(text) gave \(String(describing: result))")
    }
}

@Test func otherTextIsNotASum() {
    for text in ["", "42", "-", "2 +", "(2 + 3", "1/0", "safari", "x", "pi", "1.2.3 + 1", "2 2", "-5", "(3)", "e", "3 )"] {
        #expect(Calculator.evaluate(text) == nil, "\(text)")
    }
}

@Test func resultsReadWell() {
    #expect(Calculator.format(0.1 + 0.2, grouped: true) == "0.3")
    #expect(Calculator.format(1234567.5, grouped: true) == "1,234,567.5")
    #expect(Calculator.format(1234567.5, grouped: false) == "1234567.5")
    #expect(Calculator.format(1024, grouped: true) == "1,024")
    #expect(Calculator.format(-0.0, grouped: true) == "0")
}

@Test func matchingRanksSensibly() {
    func best(_ query: String) -> String? {
        ["Safari", "System Settings", "Visual Studio Code", "Xcode", "Google Chrome", "TextEdit", "Notes", "Café Médi"]
            .compactMap { name in Match.score(query, in: name).map { (name, $0) } }.max { $0.1 < $1.1 }?.0
    }
    #expect(best("saf") == "Safari")
    #expect(best("code") == "Visual Studio Code")
    #expect(best("vsc") == "Visual Studio Code")
    #expect(best("visual studio") == "Visual Studio Code")
    #expect(best("xc") == "Xcode")
    #expect(best("chrome") == "Google Chrome")
    #expect(best("chrm") == "Google Chrome")
    #expect(best("te") == "TextEdit")
    #expect(best("edit") == "TextEdit")
    #expect(best("cafe") == "Café Médi")
    #expect(best("zzz") == nil)
    #expect(best(" ") == nil)
}

private func text(_ text: String) -> Clip { Clip(.text(text), app: nil, date: Date()) }

@Test func historyKeepsNewestOnceAndStaysSmall() {
    var history = ClipboardHistory()
    let one = history.add(text("one")), two = history.add(text("two")), again = history.add(text("one"))
    #expect(one && two && again)
    #expect(history.clips.map(\.title) == ["one", "two"])
    let blank = history.add(text("  \n "))
    let long = history.add(text(String(repeating: "a", count: ClipboardHistory.maximumTextLength + 1)))
    #expect(!blank && !long)
    #expect(text("\n\n  hello\nworld").title == "hello")
}

@Test func pinnedClipsStayFirstAndSurvive() {
    var history = ClipboardHistory()
    history.add(text("keep"))
    history.togglePin(history.clips[0].id)
    for i in 0..<600 { history.add(text("item \(i)")) }
    #expect(history.clips.count == ClipboardHistory.maximumCount)
    #expect(history.search("").first?.title == "keep")
    history.add(text("keep"))
    #expect(history.clips[0].isPinned)
    #expect(history.search("599 ITEM").map(\.title) == ["item 599"])
    history.clear()
    #expect(history.clips.map(\.title) == ["keep"])
}

@Test func clipsAreSortedIntoKinds() {
    let kinds: [(String, ClipKind)] = [
        ("hello there", .text), ("https://example.com/a?b=1", .link), ("github.com/user/repo", .link), ("report.pdf", .text),
        ("#FF5733", .color), ("rgb(255, 87, 51)", .color), ("#hello", .text), ("someone@example.com", .email),
    ]
    for (value, kind) in kinds { #expect(text(value).kind == kind, "\(value)") }
    #expect(ColorCode("#f00") == ColorCode("rgb(255,0,0)"))
    var history = ClipboardHistory()
    history.add(text("plain"))
    history.add(Clip(.files(["/tmp/a.mov", "/tmp/b.mov"]), app: "Finder", date: Date()))
    history.add(Clip(.image(file: "x.png", width: 10, height: 20), app: nil, date: Date()))
    #expect(history.search("", kind: .file).map(\.title) == ["a.mov and 1 more"])
    #expect(history.search("b.mov").count == 1)
    #expect(history.imageFiles == ["x.png"])
}

@Test func historySavedByTheFirstVersionStillLoads() throws {
    let old = #"{"clips":[{"text":"old","app":"Notes","date":788000000}]}"#
    let history = try JSONDecoder().decode(ClipboardHistory.self, from: Data(old.utf8))
    #expect(history.clips.first?.content == .text("old"))
    let copy = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(history))
    #expect(copy.clips == history.clips)
}

@Test func conversions() {
    let rates = ["USD": 1.0, "INR": 90, "EUR": 0.9, "GBP": 0.75]
    func value(_ text: String) -> Double? { Converter.convert(text, rates: rates, home: "INR")?.value }
    let cases: [(String, Double)] = [
        ("100 usd to inr", 9000), ("$100", 9000), ("100 dollars in rupees", 9000), ("₹900 to usd", 10), ("90 eur -> gbp", 75),
        ("1,000 inr to usd", 1000.0 / 90), ("900 inr", 10), ("2*50 usd to inr", 9000), ("3 pounds to usd", 4),
        ("5 km to m", 5000), ("5 in to cm", 12.7), ("12 inches in cm", 30.48), ("10 pounds to kg", 4.5359237),
        ("72 f to c", 200.0 / 9), ("100 c to f", 212), ("-40 c to f", -40), ("1 gb to mb", 1000), ("60 mph to km/h", 96.56064),
        ("2 hours to minutes", 120), ("1 acre to sq ft", 43560), ("6 feet to m", 1.8288),
    ]
    for (text, expected) in cases {
        let result = value(text)
        #expect(result.map { abs($0 - expected) < 1e-6 } == true, "\(text) gave \(String(describing: result))")
    }
    for text in ["hello", "5 km", "5 km to kg", "5 usd to kg", "safari to go", "42", "to", "usd to inr"] {
        #expect(value(text) == nil, "\(text)")
    }
    let waiting = Converter.convert("5 usd to inr", rates: nil, home: "INR")
    #expect(waiting?.isCurrency == true && waiting?.value == nil)
    #expect(Converter.format(9289, isCurrency: true, grouped: true) == "9,289.00")
}

@Test func webAddressesAndSearches() {
    #expect(WebAddress.url(from: "github.com")?.absoluteString == "https://github.com")
    #expect(WebAddress.url(from: "localhost:3000")?.absoluteString == "http://localhost:3000")
    for text in ["main.py", "hello", "a b.com", "3.14", "file.txt", "https://"] { #expect(WebAddress.url(from: text) == nil, "\(text)") }
    #expect(SearchSite.all[0].url(for: "a&b c+d")?.absoluteString == "https://www.google.com/search?q=a%26b%20c%2Bd")
    #expect(SearchSite.match("yt lofi beats")?.query == "lofi beats")
    #expect(SearchSite.match("yt") == nil)
    #expect(SearchSite.all.last?.home?.absoluteString == "https://www.google.com")
}

@Test func combinedVolumeKeepsTheBalance() {
    var mix = VolumeMix(levels: [0.8, 0.4])
    mix.setMaster(0.4)
    #expect(mix.levels == [0.4, 0.2])
    mix.setMaster(0)
    mix.update(to: [0, 0])
    mix.setMaster(0.5)
    #expect(mix.levels == [0.5, 0.25])
    mix.update(to: [0.5, 0.26])
    #expect(mix.levels == [0.5, 0.25])
    mix.update(to: [0.5, 0.5])
    #expect(mix.levels == [0.5, 0.5])
    var silent = VolumeMix(levels: [0, 0])
    silent.setMaster(0.3)
    #expect(silent.levels == [0.3, 0.3])
}

@Test func clearingCanIncludePinnedClips() {
    var history = ClipboardHistory()
    history.add(Clip(.text("keep"), app: nil, date: Date()))
    history.togglePin(history.clips[0].id)
    history.add(Clip(.text("drop"), app: nil, date: Date()))
    history.clear()
    #expect(history.clips.map(\.title) == ["keep"])
    history.clear(keepingPinned: false)
    #expect(history.clips.isEmpty)
}

@Test func codeIsToldApartFromWriting() {
    #expect(CodeGuess.isCode("func add() {\n    return 1\n}"))
    #expect(CodeGuess.isCode("git branch -M main\ngit push"))
    #expect(!CodeGuess.isCode("Hello there,\nsee you tomorrow.\nThanks"))
    #expect(!CodeGuess.isCode("let me know"))
}

@Test func clipboardTextStaysWithinItsLimit() {
    var history = ClipboardHistory()
    history.add(Clip(.text("pinned"), app: nil, date: Date()))
    history.togglePin(history.clips[0].id)
    for index in 0..<60 {
        history.add(Clip(.text("\(index) " + String(repeating: "x", count: 90_000)), app: nil, date: Date()))
    }
    #expect(history.clips.count < 50 && history.clips.count > 40)
    #expect(history.clips.first?.title.hasPrefix("59") == true)
    #expect(history.clips.contains { $0.isPinned })
}
