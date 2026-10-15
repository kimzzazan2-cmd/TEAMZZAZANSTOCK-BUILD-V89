import Foundation
import Security
import SwiftUI

enum StockMarket: String, CaseIterable, Hashable, Identifiable {
    case us = "US"
    case kr = "KR"

    var id: String { rawValue }
    var title: String { self == .us ? "미국" : "국내" }
}

struct SymbolSelection: Equatable {
    let market: StockMarket
    let code: String
    var key: String { "\(market.rawValue):\(code)" }
}

struct BookLevel: Identifiable {
    let price: Double
    let ask: Int64
    let bid: Int64
    var id: Int64 { Int64((price * 1_000_000).rounded()) }
}

struct StockQuote {
    let selection: SymbolSelection
    let name: String
    let price: Double
    let base: Double
    let percent: Double
    let session: String
    let levels: [BookLevel]
    let bookReceivedAt: Date?
}

enum NumberText {
    static func value(_ object: Any?) -> Double {
        if let n = object as? NSNumber { return n.doubleValue }
        guard let s = object as? String else { return 0 }
        let clean = s.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "원", with: "")
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "+", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(clean) ?? 0
    }

    static func first(_ object: [String: Any], _ keys: String...) -> Double {
        for key in keys where object[key] != nil {
            let n = value(object[key])
            if n.isFinite && n != 0 { return n }
        }
        return 0
    }

    static func text(_ object: [String: Any], _ keys: String...) -> String {
        for key in keys {
            if let s = object[key] as? String, !s.isEmpty, s.lowercased() != "null" { return s }
        }
        return ""
    }
}

enum StockFormat {
    static func won(_ value: Double) -> String {
        guard value.isFinite && value > 0 else { return "—" }
        return "\(Int64(value.rounded()).formatted())원"
    }

    static func usd(_ value: Double) -> String {
        guard value.isFinite && value > 0 else { return "—" }
        return String(format: value < 1 ? "$%.4f" : "$%.2f", value)
    }

    static func percent(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return String(format: "%+.2f%%", value)
    }

    static func price(_ value: Double, market: StockMarket) -> String {
        market == .kr ? won(value) : usd(value)
    }
}

enum StockServiceError: LocalizedError {
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "서버 응답을 확인할 수 없습니다."
        case .server(let message): return message
        }
    }
}

/// The ID is an anonymous account identifier, not a brokerage login or order key.
/// Store it on this device and send it only to /api/paper/*.
private enum PaperIdentity {
    private static let service = "kr.pe.teamzzazan.stock.ios.paper"
    private static let account = "profile-v1"

    static func loadOrCreate() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let id = String(data: data, encoding: .utf8),
           id.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil {
            return id
        }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(id.utf8)
        ]
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            result = nil
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data,
               let existing = String(data: data, encoding: .utf8) { return existing }
        }
        if status == errSecSuccess { return id }
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: "paper_profile_fallback"),
           existing.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil { return existing }
        defaults.set(id, forKey: "paper_profile_fallback")
        return id
    }
}

final class StockAPI {
    static let shared = StockAPI()
    private let origin = URL(string: "https://teamzzazan.p-e.kr:8080")!
    private let paperID = PaperIdentity.loadOrCreate()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 11
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func request(_ path: String, query: [URLQueryItem] = [], method: String = "GET",
                 body: [String: Any]? = nil, paper: Bool = false) async throws -> [String: Any] {
        var url = URLComponents(url: origin, resolvingAgainstBaseURL: false)!
        url.path = path
        url.queryItems = query + [URLQueryItem(name: "_", value: String(Int(Date().timeIntervalSince1970 * 1000)))]
        guard let target = url.url else { throw StockServiceError.invalidResponse }
        var request = URLRequest(url: target)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TEAMZZAZAN-NATIVE/1.0 iOS", forHTTPHeaderField: "User-Agent")
        if paper && path.hasPrefix("/api/paper/") {
            request.setValue(paperID, forHTTPHeaderField: "X-Paper-User-ID")
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StockServiceError.invalidResponse
        }
        // Several read APIs include "error": null (or an empty string) even
        // when HTTP 200 contains usable rows. The presence of the key alone
        // does not mean that the request failed.
        guard (200..<300).contains(http.statusCode) else {
            let message = NumberText.text(object, "error")
            throw StockServiceError.server(message.isEmpty
                                           ? "서버 응답 오류 (HTTP \(http.statusCode))"
                                           : message)
        }
        let message = NumberText.text(object, "error")
        // These three list APIs can return partial rows alongside an error.
        // Their screens show the message when no rows were returned. All other
        // requests retain their normal application-error handling.
        let partialList = path == "/api/market-rankings" || path == "/api/community" || path == "/api/app-symbol-search"
        if !message.isEmpty && !(method == "GET" && partialList) {
            throw StockServiceError.server(message)
        }
        return object
    }
}

private enum BookParser {
    static func parse(_ quote: [String: Any], market: StockMarket) -> [BookLevel] {
        var book: [Int64: BookLevel] = [:]
        func merge(price: Double, ask: Int64 = 0, bid: Int64 = 0) {
            guard price.isFinite && price > 0 && (ask > 0 || bid > 0) else { return }
            let key = Int64((price * 1_000_000).rounded())
            let old = book[key]
            book[key] = BookLevel(price: price, ask: max(old?.ask ?? 0, ask), bid: max(old?.bid ?? 0, bid))
        }
        func side(_ rows: Any?, ask: Bool) {
            for case let row as [String: Any] in rows as? [Any] ?? [] {
                let price = market == .us
                    ? NumberText.first(row, "price_usd", "price")
                    : NumberText.first(row, "price_krw", "price")
                let size = Int64(max(0, NumberText.first(row, "volume", "size", "shares", "quantity")))
                merge(price: price, ask: ask ? size : 0, bid: ask ? 0 : size)
            }
        }
        func tiers(_ rows: Any?) {
            for case let row as [String: Any] in rows as? [Any] ?? [] {
                let price = market == .us
                    ? NumberText.first(row, "price_usd", "price")
                    : NumberText.first(row, "price_krw", "price")
                merge(price: price,
                      ask: Int64(max(0, NumberText.first(row, "ask_volume"))),
                      bid: Int64(max(0, NumberText.first(row, "bid_volume"))))
            }
        }
        tiers(quote["order_book_tiers"])
        tiers(quote["tiers"])
        if let depth = quote["order_book"] as? [String: Any] {
            side(depth["asks"], ask: true)
            side(depth["bids"], ask: false)
        }
        side(quote["asks"], ask: true)
        side(quote["bids"], ask: false)
        return book.values.sorted { $0.price > $1.price }
    }
}

@MainActor
final class MarketStore: ObservableObject {
    @Published private(set) var selection = SymbolSelection(market: .us, code: "AAPL")
    @Published private(set) var quote: StockQuote?
    @Published private(set) var fxRate = 0.0
    @Published private(set) var statistics: [String: Double] = [:]
    @Published private(set) var error: String?
    private var lastDepth: [BookLevel] = []
    private var lastDepthAt: Date?
    private var resolvedName = "Apple"

    func choose(market: StockMarket, code: String) {
        let next = SymbolSelection(market: market, code: code.uppercased())
        guard next != selection else { return }
        selection = next
        quote = nil
        statistics = [:]
        error = nil
        lastDepth = []
        lastDepthAt = nil
        resolvedName = next.code
    }

    func poll() async {
        let wanted = selection
        if wanted.market == .us { Task { await loadName(for: wanted) } }
        var count = 0
        while !Task.isCancelled && selection == wanted {
            await refresh(for: wanted)
            if count % 10 == 0 { await loadFX() }
            count += 1
            try? await Task.sleep(nanoseconds: wanted.market == .us ? 1_000_000_000 : 2_000_000_000)
        }
    }

    private func loadName(for wanted: SymbolSelection) async {
        guard let data = try? await StockAPI.shared.request("/api/analyze", method: "POST",
                                                            body: ["keyword": wanted.code]),
              selection == wanted else { return }
        let value = NumberText.text(data, "name")
        if !value.isEmpty { resolvedName = value }
        if let prior = quote, prior.selection == wanted {
            quote = StockQuote(selection: wanted, name: resolvedName, price: prior.price,
                               base: prior.base, percent: prior.percent, session: prior.session,
                               levels: prior.levels, bookReceivedAt: prior.bookReceivedAt)
        }
    }

    private func refresh(for wanted: SymbolSelection) async {
        do {
            let data: [String: Any]
            if wanted.market == .us {
                data = try await StockAPI.shared.request("/api/fast-price",
                    query: [URLQueryItem(name: "code", value: wanted.code)])
            } else {
                data = try await StockAPI.shared.request("/api/kr/main-analyze",
                    query: [URLQueryItem(name: "code", value: wanted.code)])
            }
            guard !Task.isCancelled && selection == wanted else { return }
            let price = wanted.market == .us
                ? NumberText.first(data, "price", "live_price_usd", "live_price")
                : NumberText.first(data, "price_krw", "price")
            guard price.isFinite && price > 0 else { throw StockServiceError.server("현재가 수신 대기") }
            let percent = wanted.market == .us
                ? NumberText.first(data, "change_pct", "live_change")
                : NumberText.first(data, "change_pct")
            let base = wanted.market == .us
                ? NumberText.first(data, "base", "previous_close")
                : (percent > -100 ? price / (1 + percent / 100) : price)
            let newDepth = BookParser.parse(data, market: wanted.market)
            if !newDepth.isEmpty { lastDepth = newDepth; lastDepthAt = Date() }
            let name = NumberText.text(data, "name")
            let details = data["details"] as? [String: Any] ?? data
            statistics = [
                "high52": NumberText.first(details, "fifty_two_high_krw", "high52w", "high_52w", "fifty_two_high"),
                "low52": NumberText.first(details, "fifty_two_low_krw", "low52w", "low_52w", "fifty_two_low"),
                "open": NumberText.first(details, "open_krw", "open", "open_price"),
                "high": NumberText.first(details, "high_krw", "high", "high_price"),
                "low": NumberText.first(details, "low_krw", "low", "low_price"),
                "volume": NumberText.first(details, "volume", "cumulative_volume", "cumulativeVolume")
            ]
            if !name.isEmpty { resolvedName = name }
            let gate = data["gate"] as? [String: Any] ?? [:]
            let status = wanted.market == .us
                ? NumberText.text(data, "market_status", "session_code")
                : NumberText.text(gate, "message")
            quote = StockQuote(selection: wanted, name: resolvedName, price: price,
                               base: base, percent: base > 0 ? (price / base - 1) * 100 : percent,
                               session: status.isEmpty ? "시세 수신 중" : status,
                               levels: lastDepth, bookReceivedAt: lastDepthAt)
            error = nil
            if wanted.market == .kr { await loadKRDepth(for: wanted) }
        } catch {
            guard selection == wanted else { return }
            self.error = error.localizedDescription
        }
    }

    private func loadKRDepth(for wanted: SymbolSelection) async {
        guard let data = try? await StockAPI.shared.request("/api/kr/orderbook",
                        query: [URLQueryItem(name: "code", value: wanted.code)]),
              selection == wanted else { return }
        let levels = BookParser.parse(data, market: .kr)
        guard !levels.isEmpty, let current = quote, current.selection == wanted else { return }
        lastDepth = levels
        lastDepthAt = Date()
        quote = StockQuote(selection: wanted, name: current.name, price: current.price,
                           base: current.base, percent: current.percent, session: current.session,
                           levels: levels, bookReceivedAt: lastDepthAt)
    }

    private func loadFX() async {
        guard let data = try? await StockAPI.shared.request("/api/fx-rate") else { return }
        let rate = NumberText.first(data, "rate")
        if rate > 0 { fxRate = rate }
    }
}
