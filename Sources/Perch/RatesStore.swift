import Foundation

/// Daily exchange rates from ExchangeRate-API (exchangerate-api.com). Only fetched when a currency is typed.
@MainActor
final class RatesStore {
    private struct Saved: Codable {
        let rates: [String: Double]
        let date: Date
        let fetched: Date
    }

    private struct Response: Decodable {
        let result: String
        let rates: [String: Double]
        let time_last_update_unix: Double
    }

    private var saved: Saved?
    private var isFetching = false
    private var lastTry = Date.distantPast
    private let file = URL.applicationSupportDirectory.appending(path: "Perch/rates.json")

    init() {
        saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }

    var rates: [String: Double]? { saved?.rates }
    var source: String {
        guard let saved else { return "Getting exchange rates…" }
        return "ExchangeRate-API, " + saved.date.formatted(.dateTime.day().month())
    }
    private(set) var didFail = false

    /// Calls `then` if newer rates arrive or the attempt fails.
    func refreshIfOld(then: @escaping () -> Void) {
        let isOld = saved.map { $0.fetched.timeIntervalSinceNow < -12 * 3600 } ?? true
        guard isOld, !isFetching, lastTry.timeIntervalSinceNow < -30 else { return }
        isFetching = true
        lastTry = Date()
        Task {
            defer {
                isFetching = false
                then()
            }
            do {
                let url = URL(string: "https://open.er-api.com/v6/latest/USD")!
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }  // it would never be freed otherwise
                let (data, _) = try await session.data(from: url)
                let response = try JSONDecoder().decode(Response.self, from: data)
                guard response.result == "success", response.rates["USD"] == 1,
                      response.rates.values.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                    throw URLError(.cannotParseResponse)
                }
                let new = Saved(rates: response.rates, date: Date(timeIntervalSince1970: response.time_last_update_unix),
                                fetched: Date())
                saved = new
                didFail = false
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                         withIntermediateDirectories: true,
                                                         attributes: [.posixPermissions: 0o700])
                try? JSONEncoder().encode(new).write(to: file, options: .atomic)
            } catch {
                didFail = true
            }
        }
    }
}
