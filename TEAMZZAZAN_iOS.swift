import WebKit
import SwiftUI
import Charts
import SafariServices
import Security

// TEAMZZAZAN iOS native, iOS 16+. Add this file to a new SwiftUI iOS App target.
// iOS V129 • LauncherActivity + V125, V127 and V129 server contracts.
// The existing server selects its native depth and Open API using an Android User-Agent.
// Until it has an iOS native selector, only these native endpoints use the same selector.
private enum Theme {
    static let bg = Color(red: 16/255, green: 18/255, blue: 23/255)
    static let panel = Color(red: 25/255, green: 31/255, blue: 41/255)
    static let panel2 = Color(red: 32/255, green: 40/255, blue: 53/255)
    static let border = Color(red: 44/255, green: 51/255, blue: 64/255)
    static let text = Color(red: 240/255, green: 243/255, blue: 249/255)
    static let sub = Color(red: 160/255, green: 170/255, blue: 186/255)
    static let red = Color(red: 240/255, green: 68/255, blue: 93/255)
    static let blue = Color(red: 91/255, green: 141/255, blue: 239/255)
    static let green = Color(red: 46/255, green: 201/255, blue: 128/255)
    static let yellow = Color(red: 1, green: 209/255, blue: 102/255)
}
private extension Dictionary where Key == String, Value == Any {
    func string(_ key: String, _ fallback: String = "") -> String {
        guard let value = self[key], !(value is NSNull) else { return fallback }
        let text = String(describing: value)
        return text.isEmpty ? fallback : text
    }
    func number(_ key: String) -> Double {
        if let n = self[key] as? NSNumber { return n.doubleValue }
        return Double(string(key).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "원", with: "")) ?? 0
    }
    func object(_ key: String) -> [String: Any] { self[key] as? [String: Any] ?? [:] }
    func rows(_ key: String) -> [[String: Any]] { self[key] as? [[String: Any]] ?? [] }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
}
private func money(_ value: Double, kr: Bool = false) -> String {
    guard value.isFinite, value > 0 else { return "-" }
    if kr { return value.formatted(.number.precision(.fractionLength(0))) + "원" }
    return "$" + value.formatted(.number.precision(.fractionLength(value < 1 ? 4 : 2)))
}
private func pct(_ value: Double) -> String { String(format: "%+.2f%%", value) }
private func query(_ fields: [String: String]) -> String {
    var components = URLComponents()
    components.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    return components.percentEncodedQuery ?? ""
}
private enum APIError: LocalizedError {
    case response(String)
    var errorDescription: String? { if case .response(let value) = self { return value }; return nil }
}
private enum API {
    static let base = URL(string: "https://teamzzazan.xyz:8080")!
    static func call(_ path: String, body: [String: Any]? = nil, key: String? = nil) async throws -> [String: Any] {
        guard let url = URL(string: path, relativeTo: base)?.absoluteURL, url.host == base.host else {
            throw APIError.response("주소가 올바르지 않습니다.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = path.hasPrefix("/api/native/stock-event") ? 65 : 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Server's native-only branch is currently tied to this exact selector.
        let native = path.hasPrefix("/api/fast-price") || path.hasPrefix("/api/openapi/")
        request.setValue(native ? "TEAMZZAZAN-NATIVE/1.0 Android" : "TEAMZZAZAN-NATIVE/1.0 iOS", forHTTPHeaderField: "User-Agent")
        if path.hasPrefix("/api/paper/") { request.setValue(PaperIdentity.get(), forHTTPHeaderField: "X-Paper-User-ID") }
        if let key, !key.isEmpty { request.setValue(key, forHTTPHeaderField: "X-TEAMZZAZAN-TRADE-KEY") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw APIError.response(json.string("error", "HTTP \(status)")) }
        return json
    }
}
private enum PaperIdentity {
    static func get() -> String {
        let service = "kr.pe.teamzzazan.paper"
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var found: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
           let bytes = found as? Data, let id = String(data: bytes, encoding: .utf8) { return id }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let insert: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                     kSecAttrService as String: service,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                     kSecValueData as String: Data(id.utf8)]
        SecItemAdd(insert as CFDictionary, nil)
        return id
    }
}
private enum TradeKey {
    static let service = "kr.pe.teamzzazan.trade"
    static func load() -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
              let bytes = found as? Data else { return "" }
        return String(data: bytes, encoding: .utf8) ?? ""
    }
    static func save(_ value: String) {
        let selector: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(selector as CFDictionary)
        guard !value.isEmpty else { return }
        var row = selector
        row[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        row[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(row as CFDictionary, nil)
    }
}

@MainActor final class StockStore: ObservableObject {
    @Published var market = "US"
    @Published var code = "AAPL"
    @Published var name = "Apple"
    @Published var tab = "quote"
    @Published var price = 0.0
    @Published var base = 0.0
    @Published var fx = 0.0
    @Published var quote: [String: Any] = [:]
    @Published var book: [String: Any] = [:]
    @Published var ranking: [String: Any] = [:]
    @Published var rankingKind = "popular"
    @Published var stockInfo: [String: Any] = [:]
    @Published var surge: [String: Any] = [:]
    @Published var priceZone: [String: Any] = [:]
    @Published var eventKind = "news"
    @Published var events: [String: Any] = [:]
    @Published var community: [String: Any] = [:]
    @Published var communitySort = "popular"
    @Published var account: [String: Any] = [:]
    @Published var accountMarket = "US"
    @Published var resumeDeadline: Date?
    private var resumeKey = ""
    @Published var halt: [String: Any] = [:]
    @Published var favorites: [[String: Any]] = []
    @Published var favorite = false
    @Published var error = ""
    @Published var lastReceipt: Date?
    @Published var paper = UserDefaults.standard.bool(forKey: "ios_paper_enabled")
    @Published var tradeReady = false
    @Published var liveTrade = false
    @Published var eventLimit = 3
    @Published var alerts: [[String: Any]] = []
    @Published var ticks: [[String: Any]] = []
    private var generation = 0
    private var running = false
    private var quoteFlight: UUID?
    private var loopID = UUID()
    private var expiry: Task<Void, Never>?
    private var auxiliary: Task<Void, Never>?
    @Published var focus = false
    @Published var saver = UserDefaults.standard.bool(forKey:"data_saver") {
        didSet { UserDefaults.standard.set(saver, forKey:"data_saver") }
    }
    @Published var recent = UserDefaults.standard.array(forKey:"recent129") as? [[String:String]] ?? []
    var band: [String:Any] {
        let b = quote.object("overnight_price_band")
        let now = Date().timeIntervalSince1970 * 1000
        guard !kr, b.flag("enabled"), b.flag("calculated"), b.flag("available"),
              b.number("revision129") == 129, b.string("symbol128").uppercased() == code,
              b.number("valid_from_ms128") <= now, now < b.number("valid_until_ms128"),
              b.number("upper_limit") > b.number("lower_limit"), b.number("lower_limit") >= 0,
              b["lower_limit"] is NSNumber else { return [:] }
        return b
    }
    private func trackDepth(_ depth: [String:Any]) {
        expiry?.cancel()
        guard !kr, depth.string("depth_session_v127") != "CLOSED" else { return }
        let ms = depth.flag("depth_policy_v127") ? max(300, depth.number("valid_for_ms_v127")+250) : 4000
        let token = generation
        expiry = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(min(ms, 120000)*1_000_000)) } catch { return }
            guard !Task.isCancelled, let self = self, self.generation == token else { return }
            self.clearDepth()
        }
    }
    private func clearDepth() {
        book = [:]; lastBook = [:]; lastTiers = []
        var q = quote
        q.removeValue(forKey:"order_book"); q.removeValue(forKey:"order_book_tiers")
        q.removeValue(forKey:"order_book_source")
        quote = q; lastQuote = q
    }
    private var fxInFlight = false
    private var lastFx: Date = .distantPast
    private var lastHalt: Date = .distantPast
    private var lastAlerts: Date = .distantPast
    private var lastQuote: [String: Any] = [:]
    private var lastBook: [String: Any] = [:]
    private var lastTiers: [[String: Any]] = []
    private var alertID = UserDefaults.standard.integer(forKey: "ios_last_watch_event")
    var change: Double { base > 0 ? (price / base - 1) * 100 : 0 }
    var kr: Bool { market == "KR" }
    var displayPrice: String { kr ? money(price, kr: true) : (fx > 0 ? money(price * fx, kr: true) : money(price)) }
    var connection: String {
        guard let lastReceipt else { return error.isEmpty ? "연결 중" : "연결 실패 · 자동 재시도" }
        let age = Date().timeIntervalSince(lastReceipt)
        return age > (kr ? 8 : (quote.string("session_code") == "CLOSED" ? 15 : 4)) ? "응답 지연 · \(Int(age))초 전" : "서버 응답 정상 · \(lastReceipt.formatted(date: .omitted, time: .standard))"
    }
    func open(_ item: [String: Any]) {
        let symbol = item.string("code", item.string("symbol")).uppercased()
        let nextMarket = item.string("market", "US").uppercased()
        guard !symbol.isEmpty, ["US", "KR"].contains(nextMarket) else { return }
        generation += 1
        expiry?.cancel(); quoteFlight = nil
        recent.removeAll { $0["code"] == symbol && $0["market"] == nextMarket }
        recent.insert(["code":symbol,"market":nextMarket,"name":item.string("name",symbol)], at:0)
        recent = Array(recent.prefix(30))
        UserDefaults.standard.set(recent,forKey:"recent129")
        market = nextMarket; code = symbol; name = item.string("name", symbol)
        price = 0; base = 0; quote = [:]; book = [:]; ticks = []
        lastQuote = [:]; lastBook = [:]; lastTiers = []
        stockInfo = [:]; surge = [:]; events = [:]; community = [:]; halt = [:]; priceZone = [:]
        resumeDeadline = nil; resumeKey = ""
        tab = "quote"; error = ""; lastReceipt = nil
        Task { await refreshSymbol(); await loadFavorites() }
    }
    func start() async {
        guard !running else { return }
        running = true
        let id = UUID()
        loopID = id
        auxiliary = Task {
            await refreshSymbol()
            guard id == loopID else { return }
            await loadFavorites(); await refreshTab()
            while id == loopID && !Task.isCancelled {
                await refreshFX()
                if market == "US", Date().timeIntervalSince(lastHalt) > 2 { await refreshHalt() }
                if Date().timeIntervalSince(lastAlerts) > (saver ? 10 : 2) { await refreshAlerts() }
                try? await Task.sleep(nanoseconds: saver ? 2_000_000_000 : 500_000_000)
            }
        }
        defer { if id == loopID { stop() } }
        while id == loopID && !Task.isCancelled {
            await refreshQuote(generation)
            let closed = !kr && quote.string("session_code") == "CLOSED"
            try? await Task.sleep(nanoseconds: closed ? 10_000_000_000 : (kr ? 2_500_000_000 : (saver ? 2_000_000_000 : 500_000_000)))
        }
    }
    func stop() {
        running = false; loopID = UUID(); auxiliary?.cancel(); auxiliary = nil
        generation += 1; quoteFlight = nil; expiry?.cancel()
        if !kr { clearDepth(); quote.removeValue(forKey:"overnight_price_band") }
    }
    private func accept(_ data: [String: Any], _ snapshot: Int) {
        guard snapshot == generation else { return }
        if !kr { mergeTicks(data) }
        var merged = data
        if !kr {
            let depth = data.object("order_book")
            if depth.flag("depth_policy_v127") || !depth.isEmpty || !data.rows("order_book_tiers").isEmpty {
                book = depth; lastBook = depth; lastTiers = data.rows("order_book_tiers")
                trackDepth(depth)
            } else {
                merged["order_book_tiers"] = lastTiers
                merged["order_book"] = lastBook
            }
        }
        quote = merged; lastQuote = merged; lastReceipt = Date(); error = ""
        let newPrice = data.number("price") > 0 ? data.number("price") : data.number("current_price")
        if newPrice > 0 { price = newPrice }
        let newBase = data.number("base") > 0 ? data.number("base") : data.number("previous_close")
        if newBase > 0 { base = newBase }
        if data.number("rate_usd_krw") > 0 { fx = data.number("rate_usd_krw") }
        if !data.object("order_book").isEmpty { book = data.object("order_book"); lastBook = book }
        if !data.rows("order_book_tiers").isEmpty { lastTiers = data.rows("order_book_tiers") }
    }
    private func mergeTicks(_ data: [String: Any]) {
        let keys = ["recent_ticks", "recent_trades", "trades", "ticks"]
        var incoming: [[String: Any]] = []
        for container in [data, data.object("data"), data.object("result"), data.object("quote"), data.object("fast_price")] {
            if let found = keys.first(where: { container[$0] is [[String: Any]] }) {
                incoming = container.rows(found)
                break
            }
        }
        guard !incoming.isEmpty else { return }
        let cumulative = max(data.number("cumulative_volume"), data.number("cumulativeVolume"))
        func quantity(_ tick: [String: Any]) -> Double {
            for key in ["tradeVolume", "trade_volume", "trade_size", "size", "quantity", "shares", "volume"] where tick.number(key) > 0 {
                return tick.number(key).rounded()
            }
            return 0
        }
        func first(_ tick: [String: Any], _ keys: [String]) -> String {
            for key in keys {
                let value = tick.string(key)
                if !value.isEmpty { return value }
            }
            return ""
        }
        func valid(_ tick: [String: Any]) -> Bool {
            let qty = quantity(tick)
            guard !tick.flag("server_aligned_live_trade"),
                  tick.number("price_usd") > 0 || tick.number("price") > 0, qty > 0 else { return false }
            let explicit = tick["tradeVolume"] != nil || tick["trade_volume"] != nil
            let ownCumulative = max(tick.number("cumulativeVolume"), tick.number("cumulative_volume"))
            return explicit || (qty != ownCumulative && qty != cumulative)
        }
        func eventTime(_ tick: [String: Any]) -> String {
            let raw = first(tick, ["source_event_ms", "event_ms", "timestamp", "dt", "time"])
            let digits = raw.filter(\.isNumber)
            return digits.count >= 10 ? digits : raw
        }
        var seenIDs = Set<String>()
        var seenValues = Set<String>()
        let sorted = (ticks + incoming).filter(valid).enumerated().sorted {
            let a = eventTime($0.element), b = eventTime($1.element)
            return a == b ? $0.offset < $1.offset : a > b
        }
        var merged: [[String: Any]] = []
        for (_, tick) in sorted {
            let stamp = first(tick, ["source_event_ms", "event_ms", "timestamp", "dt", "time"])
            let price = tick.number("price_usd") > 0 ? tick.number("price_usd") : tick.number("price")
            let signature = "\(stamp)|\(price)|\(quantity(tick))|\(first(tick, ["type", "trade_type_raw", "tradeType"]))"
            let identifier = first(tick, ["event_id", "eventId", "trade_id", "tradeId"])
            let key = identifier.isEmpty ? "value:\(signature)" : "id:\(identifier)"
            guard seenIDs.insert(key).inserted else { continue }
            if identifier.isEmpty && !stamp.isEmpty && seenValues.contains(signature) { continue }
            seenValues.insert(signature)
            merged.append(tick)
            if merged.count == 40 { break }
        }
        if !merged.isEmpty { ticks = merged }
    }
    func refreshSymbol() async {
        let snapshot = generation; let symbol = code
        do {
            if kr {
                let data = try await API.call("/api/kr/main-analyze?" + query(["code": symbol]))
                accept(data, snapshot)
                let orderBook = try await API.call("/api/kr/orderbook?" + query(["code": symbol]))
                if snapshot == generation { book = orderBook; lastBook = orderBook }
            } else {
                await refreshQuote(snapshot)
                let data = try await API.call("/api/analyze", body: ["code": symbol])
                if snapshot == generation {
                    mergeTicks(data)
                    if price == 0 { accept(data, snapshot) }
                    let resolved = data.string("company_name", data.string("name"))
                    if !resolved.isEmpty { name = resolved }
                }
            }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
    }
    func refreshQuote(_ snapshot: Int) async {
        guard quoteFlight == nil, snapshot == generation else { return }
        let token = UUID()
        quoteFlight = token
        defer { if quoteFlight == token { quoteFlight = nil } }
        do {
            if kr {
                let data = try await API.call("/api/kr/main-analyze?" + query(["code": code]))
                accept(data, snapshot)
                if snapshot == generation, let next = try? await API.call("/api/kr/orderbook?" + query(["code": code])), snapshot == generation {
                    book = next; lastBook = next
                }
            } else {
                var data = try await API.call("/api/fast-price?" + query(["code": code]))
                guard snapshot == generation else { return }
                if data.string("session_code") == "CLOSED", data.number("price") <= 0, data.number("current_price") <= 0 {
                    if quote.flag("chartCloseFallback"), price > 0 {
                        data["current_price"] = price
                        data["base"] = base
                        data["chartCloseFallback"] = true
                    } else if let chart = try? await API.call("/api/chart-data?" + query(["code": code, "range": "1M"])),
                              snapshot == generation, chart.string("code").uppercased() == code,
                              let last = chart.rows("candles").last, last.number("close") > 0 {
                        data["current_price"] = last.number("close")
                        data["chartCloseFallback"] = true
                        if data.number("base") <= 0 {
                            data["base"] = chart.rows("candles").dropLast().last?.number("close")
                        }
                    }
                }
                accept(data, snapshot)
            }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
    }
    func refreshFX() async {
        guard !fxInFlight else { return }
        fxInFlight = true; defer { fxInFlight = false; lastFx = Date() }
        if let data = try? await API.call("/api/fx-rate") {
            for key in ["rate", "usd_krw", "usdkrw", "fx_rate"] {
                if data.number(key) > 0 { fx = data.number(key); break }
            }
        }
    }
    func refreshHalt() async {
        lastHalt = Date(); let snapshot = generation
        if let data = try? await API.call("/api/halt-status?" + query(["code": code])) {
            guard snapshot == generation else { return }
            if data.flag("halt_lookup_pending") && data.string("status") == "UNKNOWN" { return }
            halt = data
            let explicit = data["remaining_sec"] is NSNumber || !data.string("resumption_trade_time_et").isEmpty
            let field = explicit ? "remaining_sec" : "next_resume_attempt_sec"
            let target = data.string(explicit ? "resumption_trade_time_et" : "next_resume_attempt_time_et")
            let key = [code,data.string("halt_date"),data.string("halt_time_et"),field,target].joined(separator:"|")
            guard ["HALTED","QUOTE_ONLY"].contains(data.string("status")),
                  let seconds = data[field] as? NSNumber else {
                resumeDeadline = nil; resumeKey = ""; return
            }
            let candidate = Date().addingTimeInterval(max(0,seconds.doubleValue - max(0,data.number("halt_cache_age_ms"))/1000))
            resumeDeadline = resumeKey == key ? min(resumeDeadline ?? candidate,candidate) : candidate
            resumeKey = key
        }
    }
    func refreshTab() async {
        switch tab {
        case "chart": break // TZMarketChart owns its requests
        case "popular": await loadRankings()
        case "stockinfo": await loadStockInfo(); await loadEvents()
        case "community": await loadCommunity()
        case "myinvest": await loadAccount()
        default: break
        }
    }
    func select(_ value: String) { tab = value; Task { await refreshTab() } }
    func loadRankings() async {
        let kind = rankingKind
        do {
            let data = try await API.call("/api/market-rankings?" + query(["kind": kind]))
            if kind == rankingKind { ranking = data }
            if data.string("status") == "loading" {
                try? await Task.sleep(nanoseconds: 800_000_000)
                if kind == rankingKind, tab == "popular" { await loadRankings() }
            }
        } catch { self.error = error.localizedDescription }
    }
    func loadStockInfo() async {
        let snapshot = generation
        let path = kr ? "/api/kr/stock-info" : "/api/stock-info"
        do {
            let data = try await API.call(path + "?" + query(["code": code]))
            if snapshot == generation { stockInfo = data }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
        if !kr {
            if let data = try? await API.call("/api/surge-ai?" + query(["code": code])) , snapshot == generation { surge = data }
            if let data = try? await API.call("/api/price-zone?" + query(["code": code])) , snapshot == generation { priceZone = data }
        }
    }
    func loadEvents() async {
        let snapshot = generation, kind = eventKind
        do {
            let data = try await API.call("/api/native/stock-events?" + query(["code": code, "market": market, "name": name, "kind": kind, "limit": String(eventLimit)]))
            if snapshot == generation, kind == eventKind { events = data }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
    }
    func loadCommunity() async {
        let snapshot = generation, sort = communitySort
        do {
            let data = try await API.call("/api/community?" + query(["code": code, "sort": sort]))
            if snapshot == generation, sort == communitySort { community = data }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
    }
    func loadAccount() async {
        let path = accountMarket == "KR" ? "/api/paper/kr/account" : "/api/paper/account"
        do { account = try await API.call(path + "?" + query(["code": code])) }
        catch { self.error = error.localizedDescription }
    }
    func paperOrder(_ side: String, qty: Int) async throws -> String {
        let symbol = code, origin = market
        let endpoint = kr ? "/api/paper/kr/order" : "/api/paper/order"
        let data = try await API.call(endpoint, body: ["side": side, "qty": qty, kr ? "code" : "ticker": symbol])
        guard symbol == code, origin == market else { throw APIError.response("종목이 변경되어 결과를 다시 확인해주세요.") }
        await loadAccount()
        return data.flag("pending") ? "장외·휴장 주문을 예약 대기열에 저장했습니다." : "모의 주문이 처리되었습니다."
    }
    func cancelPending(_ id: String) async {
        do {
            let path = accountMarket == "KR" ? "/api/paper/kr/pending/cancel" : "/api/paper/pending/cancel"
            _ = try await API.call(path, body: ["order_id": id])
            await loadAccount()
        } catch { self.error = error.localizedDescription }
    }
    func setPaper(_ enabled: Bool) {
        paper = enabled; liveTrade = false
        UserDefaults.standard.set(enabled, forKey: "ios_paper_enabled")
        if !enabled, tab == "myinvest" { tab = "quote" }
    }
    func checkTrade() async {
        let key = TradeKey.load()
        guard key.count >= 32 else { tradeReady = false; return }
        if let data = try? await API.call("/api/openapi/status", key: key) {
            tradeReady = data.flag("ready") || data.flag("configured")
        } else { tradeReady = false }
    }
    func liveOrder(_ side: String, qty: Int, type: String, limit: String, highValue: Bool, id: String) async throws -> String {
        let symbol = code, origin = market
        var body: [String: Any] = ["market": origin, "symbol": symbol, "side": side,
                                   "order_type": type, "quantity": String(qty),
                                   "confirm_high_value_order": highValue, "client_order_id": id]
        if type == "LIMIT" { body["price"] = limit }
        let data = try await API.call("/api/openapi/order", body: body, key: TradeKey.load())
        guard symbol == code, origin == market else { throw APIError.response("종목이 변경되었습니다. 증권사 주문내역을 확인해주세요.") }
        return "주문 요청 접수 · \(data.string("order_id", id))\n체결 완료 여부는 증권사 주문내역에서 확인하세요."
    }
    func loadFavorites() async {
        guard let data = try? await API.call("/api/watchlist") else { return }
        favorites = data.rows("items")
        favorite = favorites.contains { $0.string("code").uppercased() == code && $0.string("market", "US") == market }
        alertID = max(alertID, Int(data.number("last_event_id")))
    }
    func toggleFavorite() async {
        let remove = favorite
        var body: [String: Any] = ["action": remove ? "delete" : "upsert", "market": market, "code": code]
        if !remove {
            let us = market == "US"
            body["item"] = ["market": market, "code": code, "name": name, "enabled": true,
                            "conditions": ["price": ["enabled": true, "threshold": 10],
                                           "volume": ["enabled": us, "threshold": 3],
                                           "merger": ["enabled": us], "halt": ["enabled": us],
                                           "resume": ["enabled": us]]]
        }
        do { _ = try await API.call("/api/watchlist", body: body); await loadFavorites() }
        catch { self.error = error.localizedDescription }
    }
    func refreshAlerts() async {
        lastAlerts = Date()
        if let data = try? await API.call("/api/watch-alerts?" + query(["after": String(alertID)])) {
            let received = data.rows("events")
            for event in received { alertID = max(alertID, Int(event.number("id"))) }
            if !received.isEmpty { alerts = Array((received + alerts).prefix(50)); UserDefaults.standard.set(alertID, forKey: "ios_last_watch_event") }
        }
    }
}

private struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View { content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 1)) }
}
private struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(selected ? Theme.text : Theme.sub).padding(.horizontal, 11).frame(height: 38)
            .background(selected ? Color(red: 42/255, green: 56/255, blue: 80/255) : Theme.panel2,
                        in: RoundedRectangle(cornerRadius: 10)) }
        .buttonStyle(.plain)
    }
}
private struct Tabs: View {
    @ObservedObject var store: StockStore
    var body: some View {
        HStack(spacing: 2) {
            ForEach([("chart", "차트"), ("quote", "호가"), ("popular", "인기"), ("stockinfo", "종목정보"), ("community", "커뮤니티")] + (store.paper ? [("myinvest", "내 투자")] : []), id: \.0) { item in
                Button { store.select(item.0) } label: {
                    Text(item.1).font(.system(size: 11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(store.tab == item.0 ? Theme.text : Theme.sub)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(store.tab == item.0 ? Theme.panel2 : .clear, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 10).padding(.bottom, 10)
            .background(Color(red: 20/255, green: 24/255, blue: 31/255))
            .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
}

@main struct TEAMZZAZANIOSApp: App {
    var body: some Scene { WindowGroup { RootScreen().preferredColorScheme(.dark) } }
}
private struct RootScreen: View {
    @StateObject private var store = StockStore()
    @State private var search = false
    @State private var crypto = false
    @State private var settings = false
    @State private var watchlist = false
    @State private var showOrder = false
    @State private var orderSide = "BUY"
    @State private var fullBook = false
    @State private var tools = false
    @State private var compact = false
    @State private var recentList = false
    @State private var message = ""
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        VStack(spacing: 0) {
            if compact || store.focus { compactHeader } else { header }
            if store.focus {
                Button("집중 모드 종료") { store.focus = false }.font(.caption).padding(6)
            } else { Tabs(store: store) }
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    GeometryReader { proxy in Color.clear.preference(key: HeaderOffset.self, value: proxy.frame(in: .named("stockScroll")).minY) }.frame(height: 1)
                    if !store.focus {
                    HStack { Text("●").foregroundStyle(Theme.green); Text(store.quote.string("market_status", "실시간 연결 대기"))
                        Spacer(); Text(store.code) }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Chip(title: "시세 알림 설정", selected: false) { watchlist = true }
                            Chip(title: store.paper ? "모의투자 끄기" : "모의투자 켜기", selected: store.paper) { store.setPaper(!store.paper) }
                            Chip(title: "주문 API 설정", selected: false) { settings = true }
                            Chip(title: "호가 도구", selected: false) { tools = true }
                            Chip(title: "최근 종목", selected: false) { recentList = true }
                            Chip(title: "시세 복사", selected: false) { UIPasteboard.general.string = "\(store.name) (\(store.code)) · \(store.displayPrice)" }
                            Chip(title: "공유", selected: false) { share() }
                        }
                    }
                    Chip(title: "시세 도구 · 메모 / 이력 / 절약", selected: false) { tools = true }
                        .frame(maxWidth: .infinity)
                    Text(store.connection + (store.error.isEmpty ? "" : " · \(store.error)"))
                        .font(.system(size: 11)).foregroundStyle(store.error.isEmpty ? Theme.sub : Theme.yellow)
                    }
                    if !store.halt.isEmpty, ["HALTED", "QUOTE_ONLY"].contains(store.halt.string("status")) {
                        Card { VStack(alignment: .leading, spacing: 6) {
                            Text("거래정지 · \(store.halt.string("status"))").font(.headline).foregroundStyle(Theme.yellow)
                            Text(store.halt.string("reason", "공식 거래 재개 공시를 확인하세요.")).font(.caption)
                            if let deadline = store.resumeDeadline {
                                TimelineView(.periodic(from: .now, by: 1)) { clock in
                                    let left = Int(ceil(max(0,deadline.timeIntervalSince(clock.date))))
                                    let caption = store.halt["remaining_sec"] is NSNumber ? "재개 예정" : "다음 재개 시도"
                                    Text(left == 0 ? "재개 확인 중" : caption + String(format:" %02d:%02d",left/60,left%60))
                                        .font(.callout.monospacedDigit().bold())
                                }
                            }
                            Text(store.halt.string("message")).font(.caption).foregroundStyle(Theme.sub)
                        }}
                    }
                    content
                }.padding(.horizontal, 12).padding(.bottom, 34)
            }.coordinateSpace(name: "stockScroll")
                .onPreferenceChange(HeaderOffset.self) { compact = $0 < -100 }
            if store.tab == "quote" && store.paper { orderDock }
        }.background(Theme.bg).foregroundStyle(Theme.text)
            .sheet(isPresented: $search) { SearchScreen(store: store) }
            .sheet(isPresented: $crypto) { CryptoScreen() }
            .sheet(isPresented: $settings) { TradeSettings(store: store) }
            .sheet(isPresented: $watchlist) { WatchlistScreen(store: store) }
            .sheet(isPresented: $showOrder) { OrderScreen(store: store, side: orderSide) }
            .sheet(isPresented: $fullBook) { FullBookScreen(store: store) }
            .sheet(isPresented: $recentList) { Recent129(store: store) }
            .sheet(isPresented: $tools) { QuoteToolsScreen(store: store) }
            .alert("안내", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
                Button("확인") { message = "" }
            } message: { Text(message) }
            .task { if scenePhase == .active { await store.start() } }
            .onChange(of: scenePhase) { phase in
                if phase == .active { Task { await store.start() } }
                else { store.stop() }
            }
    }
    private func headerIcon(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(symbol).font(.system(size: size, weight: .medium))
            .foregroundStyle(Theme.text).frame(width: 44, height: 44) }
            .buttonStyle(.plain)
    }
    private var header: some View {
        HStack(alignment: .center, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(store.market == "KR" ? "KR STOCK · MARKET MONITOR" : "US STOCK · MARKET MONITOR")
                    .font(.system(size: 9, weight: .bold)).tracking(0.3)
                    .foregroundStyle(Color(red: 140/255, green: 155/255, blue: 179/255))
                    .padding(.bottom, 6)
                HStack(spacing: 8) {
                    Text(store.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text("LIVE").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(red: 1, green: 194/255, blue: 202/255))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color(red: 121/255, green: 51/255, blue: 61/255), in: RoundedRectangle(cornerRadius: 6))
                }
                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Text(store.displayPrice).font(.system(size: 28, weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
                    Text(pct(store.change)).font(.system(size: 13, weight: .bold))
                        .foregroundStyle(store.change >= 0 ? Theme.red : Theme.blue).lineLimit(1)
                }.padding(.top, 5)
                Text(store.kr ? "국내 시세" : money(store.price))
                    .font(.system(size: 12)).foregroundStyle(Theme.sub).padding(.top, 3)
                HStack(spacing: 2) {
                    Text("●").font(.system(size: 8)).foregroundStyle(Theme.green)
                    Text(" USD/KRW  " + (store.fx > 0 ? String(format: "%.2f", store.fx) : "연결 중"))
                        .font(.system(size: 10)).foregroundStyle(Theme.sub)
                }.padding(.top, 5)
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                headerIcon(store.favorite ? "★" : "☆", size: 25) { Task { await store.toggleFavorite() } }
                headerIcon("⌕", size: 23) { search = true }
                headerIcon("₿", size: 20) { crypto = true }
            }.fixedSize()
        }.padding(16).frame(minHeight: 114)
            .background(Color(red: 20/255, green: 24/255, blue: 31/255))
    }
    private var compactHeader: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name).font(.system(size: 12)).foregroundStyle(Theme.sub).lineLimit(1)
                HStack(spacing: 7) {
                    Text(store.displayPrice).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text(pct(store.change)).font(.system(size: 12, weight: .bold))
                        .foregroundStyle(store.change >= 0 ? Theme.red : Theme.blue)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            headerIcon(store.favorite ? "★" : "☆", size: 21) { Task { await store.toggleFavorite() } }
            headerIcon("⌕", size: 20) { search = true }
        }.padding(.horizontal, 14).frame(height: 64)
            .background(Color(red: 20/255, green: 24/255, blue: 31/255))
            .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
    }
    @ViewBuilder private var content: some View {
        switch store.tab {
        case "chart": ChartScreen(store: store)
        case "popular": PopularScreen(store: store)
        case "stockinfo": StockInfoScreen(store: store)
        case "community": CommunityScreen(store: store)
        case "myinvest": AccountScreen(store: store)
        default: QuoteScreen(store: store, fullBook: $fullBook)
        }
    }
    private var orderDock: some View {
        VStack(spacing: 7) {
            HStack { Chip(title: "모의투자", selected: !store.liveTrade) { store.liveTrade = false }
                if store.tradeReady { Chip(title: "실전 주문", selected: store.liveTrade) { store.liveTrade = true } }
                Spacer()
                Text(store.liveTrade ? "실계좌" : "가상자금").font(.caption).foregroundStyle(store.liveTrade ? Theme.yellow : Theme.green) }
            HStack(spacing: 10) {
                Button("판매하기") { orderSide = "SELL"; showOrder = true }
                    .frame(maxWidth: .infinity).frame(height: 54).background(Theme.blue, in: RoundedRectangle(cornerRadius: 14))
                Button("구매하기") { orderSide = "BUY"; showOrder = true }
                    .frame(maxWidth: .infinity).frame(height: 54).background(Theme.red, in: RoundedRectangle(cornerRadius: 14))
            }.font(.headline).buttonStyle(.plain)
        }.padding(.horizontal, 14).padding(.top, 7).padding(.bottom, 4).background(Theme.panel)
    }
    private func share() {
        let text = "\(store.name) (\(store.code)) · \(store.displayPrice) · \(pct(store.change))"
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow?.rootViewController?.present(activity, animated: true)
    }
}
private struct HeaderOffset: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct LadderLevel {
    let price: Double
    let ask: Double
    let bid: Double
    let badge: String
    let indicative: Bool
}
private struct BandDetails129: View {
    let b: [String:Any]
    @State private var show = false
    var body: some View {
        let ats = b.string("phase") == "ATS"
        let name = ats ? "대체거래소" : "통합(LULD)"
        let ref = money(b.number("consolidated_reference"))
        let rate = String(format:"%.1f%%",20*b.number("leverage"))
        let close = money(b.number("close_reference"))
        let minimum = money(b.number("minimum_distance"))
        let details = ats ? "19:30 기준가 \(ref) ±20%" :
            "종가 \(close) · 19:30 기준가 \(ref)\n높은 값에서 상한, 낮은 값에서 하한 계산\n적용 비율 \(rate) · 최소 폭 \(minimum)"
        Button(name+" · 상·하한가 계산 기준  ⓘ") { show = true }
            .font(.caption.bold()).foregroundStyle(Theme.sub).padding(6)
            .alert(name,isPresented:$show) { Button("확인") {} } message: {
                Text(details+"\n"+b.string("reference_date")+" 미국 동부 기준 · 추정치")
            }
    }
}
private struct LadderColumns129: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 350
        return CGSize(width:w,height:subviews.count == 3 ? 28 : 19*44)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let separated = subviews.count == 5
        let unit = max(0,bounds.width - (separated ? 2 : 0)) / 3.1
        var x = bounds.minX
        for (i,view) in subviews.enumerated() {
            let w:CGFloat = separated && i % 2 == 1 ? 1 : (i == subviews.count/2 ? 1.2 : 0.95)*unit
            view.place(at:CGPoint(x:x,y:bounds.minY),anchor:.topLeading,proposal:ProposedViewSize(width:w,height:bounds.height))
            x += w
        }
    }
}
private struct QuoteScreen: View {
    @ObservedObject var store: StockStore
    @Binding var fullBook: Bool
    private var rawTiers: [[String: Any]] {
        store.kr ? store.book.rows("tiers") : store.quote.rows("order_book_tiers")
    }
    private func value(_ row: [String: Any]) -> Double {
        for key in (store.kr ? ["price_krw", "price"] : ["price_usd", "price"]) where row.number(key) > 0 { return row.number(key) }
        return 0
    }
    private var ladder: [LadderLevel?] {
        var levels: [Double: LadderLevel] = [:]
        let closed = store.quote.object("order_book").string("depth_session_v127", store.quote.string("session_code")) == "CLOSED"
        func add(_ price: Double, _ ask: Double, _ bid: Double, _ badge: String = "", _ indicative: Bool = false, displayLevel: Bool = false) {
            guard price.isFinite, price > 0, ask > 0 || bid > 0 || store.kr || (closed && displayLevel) else { return }
            let key = (price * 1_000_000).rounded() / 1_000_000
            let old = levels[key]
            levels[key] = LadderLevel(price: key, ask: max(old?.ask ?? 0, ask), bid: max(old?.bid ?? 0, bid),
                                      badge: badge.isEmpty ? (old?.badge ?? "") : badge,
                                      indicative: indicative || (old?.indicative ?? false))
        }
        if store.kr, store.price > 0 {
            let current = store.price
            let tick: Double = current < 2000 ? 1 : current < 5000 ? 5 : current < 20000 ? 10 :
                               current < 50000 ? 50 : current < 200000 ? 100 : current < 500000 ? 500 : 1000
            for offset in -9...9 { add(current + Double(offset) * tick, 0, 0) }
        }
        for row in rawTiers { add(value(row), row.number("ask_volume"), row.number("bid_volume"), row.string("badge"), row.flag("is_indicative"), displayLevel: row.flag("display_level")) }
        let depth = store.kr ? store.book : store.quote.object("order_book")
        for row in depth.rows("asks") { add(value(row), row.number("volume") > 0 ? row.number("volume") : row.number("size"), 0) }
        for row in depth.rows("bids") { add(value(row), 0, row.number("volume") > 0 ? row.number("volume") : row.number("size")) }
        if !store.kr, closed || !levels.isEmpty, store.price > 0 {
            let p = (store.price * 1_000_000).rounded() / 1_000_000
            if levels[p] == nil { levels[p] = LadderLevel(price:p,ask:0,bid:0,badge:"",indicative:false) }
        }
        let sorted = levels.values.sorted { $0.price > $1.price }
        guard !sorted.isEmpty else { return Array(repeating: nil, count: 19) }
        if store.kr { return Array(sorted.prefix(19)).map(Optional.some) }
        let center = store.halt.number("indicative_match_price") > 0 ? store.halt.number("indicative_match_price") : store.price
        let anchor = sorted.indices.min { abs(sorted[$0].price - center) < abs(sorted[$1].price - center) } ?? 0
        let start = max(0, anchor - 9)
        let end = min(sorted.count, start + 19)
        let chosen = Array(sorted[start..<end])
        let topPadding = max(0, 9 - (anchor - start))
        let front: [LadderLevel?] = Array(repeating: nil, count: topPadding)
        let combined = front + chosen.map(Optional.some)
        return Array(combined.prefix(19)) + Array(repeating: nil, count: max(0, 19 - combined.count))
    }
    var body: some View {
        let levels = ladder
        let maxAsk = max(1, levels.compactMap { $0?.ask }.max() ?? 1)
        let maxBid = max(1, levels.compactMap { $0?.bid }.max() ?? 1)
        VStack(spacing: 0) {
            LadderColumns129 {
                columnTitle("매도 잔량", "주", color: Color(red: 138/255, green: 181/255, blue: 1)).frame(maxWidth: .infinity)
                columnTitle("호가", store.kr ? "원" : "원 · USD", color: Theme.text).frame(maxWidth: .infinity)
                columnTitle("매수 잔량", "주", color: Color(red: 1, green: 139/255, blue: 158/255)).frame(maxWidth: .infinity)
            }.frame(height: 28).padding(.top, 8)
            if store.quote.flag("chartCloseFallback") {
                Text("장 마감 · 차트 종가 기준").font(.caption).foregroundStyle(Theme.sub)
            }
            Chip(title: "호가 전체 보기  ↗", selected: false) { fullBook = true }
                .frame(maxWidth: .infinity).padding(.bottom, 6)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing:2) {
                    if !store.band.isEmpty { BandDetails129(b:store.band) }
                    limitPin(up:true)
                }
            }.padding(.bottom,1)
            LadderColumns129 {
                VStack(spacing: 0) {
                    ForEach(0..<19, id: \.self) { index in
                        if index < (store.kr ? 9 : 13) {
                            DepthTrack(volume: levels[index]?.ask ?? 0, maximum: maxAsk, ask: true)
                        } else if index == (store.kr ? 9 : 13) {
                            let strength = store.quote.string("exec_strength", "-")
                            HStack { Text("체결강도"); Spacer(); Text(strength).foregroundStyle((Double(strength.replacingOccurrences(of: "%", with: "")) ?? 0) >= 100 ? Theme.red : Theme.blue) }
                                .font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.sub)
                                .padding(.horizontal, 6).frame(height: 44)
                        } else if !store.kr {
                            CompactTradePair(ticks: store.ticks, firstIndex: (index - 14) * 2, fx: store.fx)
                                .clipped().animation(.easeOut(duration:0.16),value:store.ticks.first?.string("source_event_ms"))
                        } else {
                            Color.clear.frame(height: 44)
                        }
                    }
                }.frame(maxWidth: .infinity)
                Rectangle().fill(Theme.border).frame(width: 1)
                VStack(spacing: 0) {
                    ForEach(0..<19, id: \.self) { index in
                        priceCell(levels[index], index: index)
                    }
                }.frame(maxWidth: .infinity)
                Rectangle().fill(Theme.border).frame(width: 1)
                VStack(spacing: 0) {
                    ForEach(0..<19, id: \.self) { index in
                        if !store.kr || index > 9 { DepthTrack(volume: levels[index]?.bid ?? 0, maximum: maxBid, ask: false) }
                        else { Rectangle().fill(Theme.border.opacity(0.12)).frame(height: 1).frame(height: 44) }
                    }
                }.frame(maxWidth: .infinity)
            }
            .background(Color(red: 24/255, green: 29/255, blue: 38/255), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border, lineWidth: 1))
            .overlay {
                if !store.kr && levels.allSatisfy({ $0 == nil }) {
                    Text("호가 수신 대기").font(.caption.bold()).foregroundStyle(Theme.sub)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in limitPin(up:false) }.padding(.top,1)
            if ["HALTED", "QUOTE_ONLY"].contains(store.halt.string("status")) {
                Chip(title: "KIT 호가 전체 보기  ↗", selected: false) { fullBook = true }
                    .frame(maxWidth: .infinity).padding(.top, 7)
            }
            marketStats.padding(.top, 12)
        }
    }
    private func columnTitle(_ label: String, _ unit: String, color: Color) -> some View {
        VStack(spacing: 2) { Text(label).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(unit).font(.system(size: 9)).foregroundStyle(Theme.sub) }
    }
    private func priceCell(_ row: LadderLevel?, index: Int) -> some View {
        let price = row?.price ?? 0
        let change = store.base > 0 && price > 0 ? (price / store.base - 1) * 100 : 0
        let isCurrent = price > 0 && store.price > 0 && abs(price - store.price) < (store.kr ? 0.5 : (store.price >= 1 ? 0.005 : 0.00005))
        let tint = change >= 0 ? Theme.red : Theme.blue
        return VStack(spacing: 1) {
            HStack(spacing: 4) {
                if let badge = row?.badge, !badge.isEmpty {
                    Text(badge).font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 3).padding(.vertical, 1)
                        .background(Color(red: 88/255, green: 93/255, blue: 105/255), in: RoundedRectangle(cornerRadius: 7))
                }
                Text(price > 0 ? (store.kr ? money(price, kr: true) : (store.fx > 0 ? money(price * store.fx, kr: true) : "-")) : " ")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            HStack(spacing: 0) {
                Text(price > 0 && store.base > 0 ? pct(change) : "")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(tint)
                if price > 0 && !store.kr {
                    Text("  " + money(price)).font(.system(size: 9))
                        .foregroundStyle(Color(red: 165/255, green: 175/255, blue: 192/255))
                }
            }.lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity).frame(height: 44)
            .background(isCurrent ? Color(red: 41/255, green: 55/255, blue: 75/255) :
                        (row?.indicative == true ? Color(red: 42/255, green: 38/255, blue: 27/255) : .clear),
                        in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(isCurrent ? Color(red: 182/255, green: 205/255, blue: 238/255) :
                      (row?.indicative == true ? Theme.yellow : .clear), lineWidth: isCurrent || row?.indicative == true ? 1 : 0))
    }
    private func limitPin(up: Bool) -> some View {
        let band = store.band
        let limit = band.number(up ? "upper_limit" : "lower_limit")
        let tag = (up ? "▲ 상한가" : "▼ 하한가") + (band.isEmpty ? " 대기" : " (추정)")
        let color = up ? Theme.red : Theme.blue
        return HStack(spacing: 0) {
            Text(up ? "-" : " ").frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                Text(tag).font(.system(size: 9, weight: .bold))
                Text(band.isEmpty ? "—" : limit == 0 ? "$0.00" : money(limit)).font(.system(size: 13, weight: .bold))
            }.frame(maxWidth: .infinity)
            Text(up ? " " : "-").frame(maxWidth: .infinity)
        }.font(.system(size: 10)).foregroundStyle(color).frame(height: 44)
            .background(up ? Color(red: 46/255, green: 30/255, blue: 37/255) :
                            Color(red: 26/255, green: 34/255, blue: 50/255), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(up ? Color(red: 126/255, green: 60/255, blue: 72/255) :
                     Color(red: 52/255, green: 76/255, blue: 120/255), lineWidth: 1))
    }
    private var marketStats: some View {
        Card { VStack(alignment: .leading, spacing: 8) {
            Text("시장 정보").font(.system(size: 14, weight: .bold))
            HStack { stat("시가", store.quote.number("open")); stat("고가", store.quote.number("high")) }
            HStack { stat("저가", store.quote.number("low")); stat("기준가", store.base) }
            HStack { Text("거래량"); Spacer(); Text(store.quote.string("cumulative_volume", store.quote.string("volume", "-"))) }
                .font(.system(size: 11)).foregroundStyle(Theme.sub)
            Text("호가 출처 · " + store.quote.string("order_book_source", store.book.string("source", "수신 대기")))
                .font(.system(size: 9)).foregroundStyle(Theme.sub)
        }}
    }
    private func stat(_ name: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 10)).foregroundStyle(Theme.sub)
            Text(money(value, kr: store.kr)).font(.system(size: 12, weight: .bold))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Theme.panel2, in: RoundedRectangle(cornerRadius: 8))
    }
}
private struct DepthTrack: View {
    let volume: Double
    let maximum: Double
    let ask: Bool
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: ask ? .trailing : .leading) {
                if volume > 0 {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(ask ? Theme.blue.opacity(0.22) : Theme.red.opacity(0.22))
                        .frame(width: geometry.size.width * max(0.06, min(1, volume / maximum)), height: 38)
                } else { Theme.border.opacity(0.12).frame(height: 1) }
                if volume > 0 {
                    Text(volume.formatted(.number.precision(.fractionLength(0))))
                        .font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(ask ? Color(red: 138/255, green: 181/255, blue: 1) : Color(red: 1, green: 139/255, blue: 158/255))
                        .frame(maxWidth: .infinity, alignment: ask ? .trailing : .leading).padding(.horizontal, 7)
                }
            }.frame(height: 44)
        }.frame(height: 44).animation(.easeOut(duration:0.16),value:volume)
    }
}
private struct CompactTradePair: View {
    let ticks: [[String: Any]]
    let firstIndex: Int
    let fx: Double
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { offset in
                let index = firstIndex + offset
                if ticks.indices.contains(index) {
                    let tick = ticks[index]
                    let usd = tick.number("price_usd") > 0 ? tick.number("price_usd") : tick.number("price")
                    let volume = tradeQuantity(tick)
                    let side = tick.string("type").uppercased()
                    HStack(spacing: 0) {
                        Text(usd > 0 && fx > 0 ? (usd * fx).rounded().formatted(.number.precision(.fractionLength(0))) : "-")
                            .foregroundStyle(Color(red: 185/255, green: 196/255, blue: 214/255))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(volume > 0 ? volume.formatted(.number.precision(.fractionLength(0))) : "-")
                            .fontWeight(.bold).foregroundStyle(side == "BUY" ? Theme.red : side == "SELL" ? Theme.blue : Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 22)
                        .id(tick.string("event_id",tick.string("source_event_ms",tick.string("dt"))))
                        .transition(.asymmetric(insertion:.move(edge:.top).combined(with:.opacity),removal:.opacity))
                } else {
                    Color.clear.frame(height: 22)
                }
            }
        }.padding(.horizontal, 5).frame(height: 44)
            .background(Color(red: 24/255, green: 29/255, blue: 38/255))
    }
    private func tradeQuantity(_ tick: [String: Any]) -> Double {
        for key in ["tradeVolume", "trade_volume", "trade_size", "size", "quantity", "shares", "volume"] where tick.number(key) > 0 {
            return tick.number(key).rounded()
        }
        return 0
    }
}
private struct BookRow: View {
    let row: [String: Any]
    let current: Double
    let base: Double
    let fx: Double
    let kr: Bool
    var body: some View {
        let value = kr ? (row.number("price_krw") > 0 ? row.number("price_krw") : row.number("price")) :
                         (row.number("price_usd") > 0 ? row.number("price_usd") : row.number("price"))
        let change = base > 0 ? (value / base - 1) * 100 : 0
        HStack(spacing: 2) {
            Text(row.number("ask_volume") > 0 ? row.string("ask_volume") : " ").frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.blue)
            VStack(spacing: 2) {
                Text(kr ? money(value, kr: true) : (fx > 0 ? money(value * fx, kr: true) : "-"))
                    .font(.system(size: 13, weight: .bold))
                HStack(spacing: 0) {
                    Text(pct(change)).foregroundStyle(change >= 0 ? Theme.red : Theme.blue)
                    if !kr { Text("  " + money(value)).foregroundStyle(Theme.sub) }
                }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity)
            Text(row.number("bid_volume") > 0 ? row.string("bid_volume") : " ").frame(maxWidth: .infinity, alignment: .trailing).foregroundStyle(Theme.red)
        }.font(.system(size: 11, design: .monospaced)).frame(height: 43)
            .background(current > 0 && abs(current - value) < (kr ? 0.5 : (current < 1 ? 0.00005 : 0.005)) ? Theme.panel2 : .clear)
            .overlay(alignment: .bottom) { Theme.border.frame(height: 0.5) }
    }
}
private struct FullBookScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 0) {
                Text("\(store.name) · \(store.displayPrice)").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding()
                ForEach(Array((store.kr ? store.book.rows("tiers") : store.quote.rows("order_book_tiers")).enumerated()), id: \.offset) { pair in
                    let row = pair.element
                    BookRow(row: row, current: store.price, base: store.base, fx: store.fx, kr: store.kr)
                }
                if store.quote.rows("order_book_tiers").isEmpty && store.book.rows("tiers").isEmpty { Text("호가 수신 대기").foregroundStyle(Theme.sub).padding() }
            }.padding(.horizontal, 12) }
            .background(Theme.bg).navigationTitle("전체 호가").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("닫기") { dismiss() } }
        }.preferredColorScheme(.dark)
    }
}
private struct Candle: Identifiable {
    let id: Int; let time: String; let close: Double; let high: Double; let low: Double
    let volume: Double; let ma5: Double?; let ma20: Double?
}
private struct ChartScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.scenePhase) private var phase
    @State private var height: CGFloat = 730
    private var prints: [[String:Any]] {
        var rows = store.ticks
        let q = store.quote
        if !q.flag("historical"), q.string("market_source").contains("TossInvest WebSocket"),
           q.number("stream_source_event_ms") > 0, q.number("price") > 0 {
            rows.append(["source_event_ms":q.number("stream_source_event_ms"),"price":q.number("price"),"streamOnly":true])
        }
        return rows
    }

    var body: some View {
        TZMarketChart(market: store.market, ticker: store.code, price: store.price, fx: store.fx,
                      active: phase == .active, prints: prints, height: $height)
            .id(store.market + ":" + store.code)
            .frame(maxWidth: .infinity).frame(height: height)
    }
}

// The renderer is packaged in the app. It can only request the three chart feeds.
private struct TZMarketChart: UIViewControllerRepresentable {
    let market: String
    let ticker: String
    let price: Double
    let fx: Double
    let active: Bool
    let prints: [[String:Any]]
    @Binding var height: CGFloat

    func makeUIViewController(context: Context) -> TZChartController {
        let controller = TZChartController(self)
        controller.loadViewIfNeeded()
        return controller
    }
    func updateUIViewController(_ view: TZChartController, context: Context) {
        view.refresh(self)
    }
    static func dismantleUIViewController(_ view: TZChartController, coordinator: ()) {
        view.stop()
    }
}

@MainActor private final class TZChartRelay: NSObject, WKScriptMessageHandler {
    weak var owner: TZChartController?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let object = message.body as? [String: Any] else { return }
        owner?.receive(object)
    }
}

@MainActor private final class TZChartController: UIViewController, WKNavigationDelegate {
    private var input: TZMarketChart
    private var browser: WKWebView!
    private var task: Task<Void, Never>?
    private var loaded = false
    private var stopped = false
    private var expanded: UIViewController?
    private var prefsKey: String { "tz.chart.android.v1" }
    private var anchorKey: String { prefsKey + "." + input.market + "." + input.ticker }

    init(_ input: TZMarketChart) {
        self.input = input
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let config = WKWebViewConfiguration()
        let relay = TZChartRelay()
        relay.owner = self
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(relay, name: "tzChart")
        browser = WKWebView(frame: .zero, configuration: config)
        browser.navigationDelegate = self
        browser.isOpaque = false
        browser.scrollView.bounces = false
        browser.scrollView.contentInsetAdjustmentBehavior = .never
        browser.scrollView.pinchGestureRecognizer?.isEnabled = false
        browser.scrollView.isScrollEnabled = false
        install(in: self)
        browser.loadHTMLString(tzChartDocument, baseURL: nil)
    }
    private func install(in host: UIViewController) {
        browser.removeFromSuperview()
        host.view.backgroundColor = UIColor(red: 22/255, green: 22/255, blue: 27/255, alpha: 1)
        host.view.addSubview(browser)
        browser.translatesAutoresizingMaskIntoConstraints = false
        let guide = host.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            browser.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            browser.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            browser.topAnchor.constraint(equalTo: guide.topAnchor),
            browser.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        ])
    }
    private func setFull(_ full: Bool) {
        if full && expanded == nil {
            let page = UIViewController()
            page.modalPresentationStyle = .fullScreen
            expanded = page
            install(in: page)
            browser.scrollView.isScrollEnabled = true
            present(page, animated: true)
        } else if !full, let page = expanded {
            expanded = nil
            install(in: self)
            browser.scrollView.isScrollEnabled = false
            page.dismiss(animated: true)
        }
        send(["type": "expand", "full": full])
    }
    func stop() {
        stopped = true
        task?.cancel()
        browser?.configuration.userContentController.removeScriptMessageHandler(forName: "tzChart")
        browser?.stopLoading()
        expanded?.dismiss(animated: false)
        expanded = nil
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard !stopped else { return }
        task?.cancel()
        loaded = false
        webView.loadHTMLString(tzChartDocument, baseURL: nil)
    }
    private func send(_ packet: [String: Any]) {
        guard loaded && !stopped else { return }
        browser.callAsyncJavaScript("window.tzReceive(packet)", arguments: ["packet": packet],
                                    in: nil, in: .page, completionHandler: nil)
    }
    func refresh(_ value: TZMarketChart) {
        guard input.market == value.market, input.ticker == value.ticker else { return }
        let resume = !input.active && value.active
        let changed = input.price != value.price || input.fx != value.fx || input.active != value.active || !value.prints.isEmpty
        input = value
        guard changed else { return }
        send(["type": "quote", "price": value.price, "fx": value.fx, "active": value.active, "resume": resume, "prints":value.prints])
    }
    func receive(_ m: [String: Any]) {
        guard !stopped, let type = m["type"] as? String else { return }
        switch type {
        case "ready":
            loaded = true
            send(["type": "init", "prints":input.prints, "ticker": input.ticker, "market": input.market,
                  "price": input.price, "fx": input.fx, "active": input.active,
                  "settings": UserDefaults.standard.string(forKey: prefsKey) ?? "{}",
                  "anchor": UserDefaults.standard.double(forKey: anchorKey)])
            if expanded != nil { send(["type": "expand", "full": true]) }
        case "save":
            if let settings = m["settings"] as? String, settings.utf8.count < 16000 {
                UserDefaults.standard.set(settings, forKey: prefsKey)
                UserDefaults.standard.set((m["anchor"] as? NSNumber)?.doubleValue ?? 0, forKey: anchorKey)
            }
        case "height":
            if let n = m["height"] as? NSNumber {
                let newHeight = min(3600, max(300, CGFloat(n.doubleValue)))
                if input.height != newHeight { input.height = newHeight }
            }
        case "expand": setFull(m["full"] as? Bool ?? false)
        case "load": fetch(m)
        default: break
        }
    }
    private func fetch(_ m: [String: Any]) {
        guard let serial = m["serial"] as? Int, let mode = m["mode"] as? String else { return }
        var fields = ["code": input.ticker, "market": input.market]
        let route: String
        switch mode {
        case "minute":
            route = "/api/native/minute-chart"
        case "tick":
            guard let count = m["count"] as? Int, [1,10,30,60,120].contains(count) else { return }
            route = "/api/native/tick-chart"
            fields["count"] = String(count)
            if let day = m["day"] as? String, day.count == 10 { fields["day"] = day }
        case "day":
            guard let key = m["range"] as? String, ["1D","1W","1M","3M","1Y"].contains(key) else { return }
            route = input.market == "KR" ? "/api/kr/chart-data" : "/api/chart-data"
            fields = ["code": input.ticker, "range": key]
        default: return
        }
        for key in ["before","after"] {
            if let value = m[key] as? NSNumber, value.int64Value > 0 { fields[key] = String(value.int64Value) }
        }
        let url = route + "?" + query(fields)
        task?.cancel()
        task = Task { @MainActor [weak self] in
            var packet: [String: Any] = ["type": "data", "serial": serial]
            do { packet["data"] = try await API.call(url) }
            catch { packet["missing"] = error.localizedDescription.contains("404") }
            guard !Task.isCancelled else { return }
            self?.send(packet)
        }
    }
}
private let tzChartDocument = ####"""
<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1.0,maximum-scale=1.0,user-scalable=no"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
<style>
:root{color-scheme:dark;--b:#398ff8;--m:#a0a0ab}*{box-sizing:border-box}body{margin:0;background:#16161b;color:#eeeef3;font:13px -apple-system,system-ui,sans-serif;-webkit-user-select:none}main{padding:6px 4px}header,nav,#ranges,footer{display:flex;align-items:center;gap:3px}button{font:inherit;color:#c5c5cd;border:0;min-height:38px;background:none;flex:1;border-radius:9px;touch-action:manipulation;padding:0 5px}button:active,.chosen{background:#27272f;color:white}header button{flex:0 0 40px;height:44px;font-size:19px}#money{font-size:14px}#detail{flex:1;text-align:left;color:var(--b);font-weight:600;font-size:14px}nav button,#ranges button{font-size:12px}#interval{flex:0 0 80px;background:#27272f;color:white;font-size:13px}#source,#foot{color:var(--m);font-size:10px;padding:6px 6px 0;line-height:1.4;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#plot{position:relative}#axis{position:absolute;right:0;top:0;touch-action:none;width:66px;height:100%}canvas{display:block;width:100%;touch-action:pan-y}#shade{position:fixed;inset:0;z-index:3;background:#07070a88;display:flex;justify-content:center;align-items:flex-start;padding-top:8px}section{width:100%;max-width:580px;max-height:min(94%,540px);display:flex;flex-direction:column;padding:12px 14px 18px;background:#21212a;border-radius:18px}#list{overflow:auto;min-height:100px;overscroll-behavior:contain}h3{margin:6px;font-size:16px;flex:1}#list label{display:flex;align-items:center;min-height:42px;gap:6px;border-bottom:1px solid #37373f}input[type=checkbox]{accent-color:var(--b);width:18px;height:18px}input[type=number]{width:62px;background:#30303a;color:white;font-size:16px;min-height:32px;border:none;border-radius:6px;padding:4px;user-select:text}#list small{color:var(--m);margin-right:4px}.settings{display:flex;gap:8px;flex-wrap:wrap;padding:5px 2px 8px 24px}footer{padding-top:10px}#apply{background:#287be0;color:white;flex:2}#list h4{color:var(--m);margin:12px 0}.choices{display:grid;grid-template-columns:repeat(4,1fr);gap:6px}#tabs{display:flex;gap:4px}#tabs .chosen,.choices .chosen{background:#263f64;color:#acd1ff}[hidden]{display:none!important}
</style></head><body><main>
<header><button id="detail">✓ 자세한 차트</button><button id="money" aria-label="통화 전환">원</button><button id="expand" aria-label="전체화면">⤢</button><button id="prefs" aria-label="차트 설정">⚙︎</button></header>
<div id="plot"><canvas aria-label="가격과 거래량 차트"></canvas><div id="axis"></div></div><nav><button id="left">‹</button><button id="auto">자동</button><button id="latest">최신</button><button id="right">›</button></nav>
<div id="ranges"><button id="interval">1분 ▾</button><button data-r="1W">1주</button><button data-r="1M">1개월</button><button data-r="3M">3개월</button><button data-r="1Y">1년</button></div><div id="source">데이터를 불러오는 중…</div><div id="foot"></div></main>
<div id="shade" hidden><section><header><h3></h3><button id="dismiss" aria-label="닫기">×</button></header><div id="tabs"></div><div id="list"></div><footer><button id="reset">초기화</button><button id="apply">적용</button></footer></section></div>
<script>
"use strict";
const keys=["ma5","ma20","ma60","ma120","bb","volume","obv","rsi","macd","ichi","super","profile","env","fract","ema","sar","channel","vwap","avwap","mass","mom","volosc","bbp","bbw","stoch","srsi","willr","disparity","intensity","chaikin","trix","ppo","ad","adx","atr","cci","dmi","mfi","roc","rmi"];
const enabled=[true,true,true,true,false,true,true,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false,false];
const labels=["이동평균선 MA5","이동평균선 MA20","이동평균선 MA60","이동평균선 MA120","볼린저 밴드","거래량","OBV","RSI","MACD","일목균형표","슈퍼트렌드","매물대분석","엔벨로프","윌리엄스 프랙탈","지수이동평균선","파라볼릭 SAR","프라이스 채널","VWAP","고정된 VWAP","매스 인덱스","모멘텀","볼륨 오실레이터","볼린저 밴드 %B","볼린저 밴드폭","스토캐스틱","스토캐스틱 RSI","윌리엄스 R","이격도","일중 강도 지수","체이킨 오실레이터","트릭스","프라이스 오실레이터","AD 라인","ADX","ATR","CCI","DMI","MFI","ROC","RMI"];
const params=["ema","bb","bbdev","env","envpct","channel","rsi","macdfast","macdslow","macdsignal","volma","atr","adx","superatr","supermult","mom","roc","volfast","volslow","stoch","stochk","stochd","srsi","willr","disparity","intensity","trix","cci","mfi","rmi","rmimom","sarstep","sarmax"];
const pvals=[20,20,2,20,2,20,14,12,26,9,20,14,14,10,3,10,12,5,10,14,3,3,14,14,20,21,15,20,14,20,5,.02,.2];
function technical(bars,config,anchor){
 const c=bars.map(x=>x.c),h=bars.map(x=>x.h),l=bars.map(x=>x.l),v=bars.map(x=>x.v),time=bars.map(x=>x.ms),n=c.length;
 const plots={}, put=(k,...v)=>plots[k]=v, q=(k,d)=>config[k]??d, p=(k,d)=>Math.max(2,Math.min(300,Math.trunc(q(k,d))));
 const empty=n=>new Float64Array(n).fill(NaN),ok=Number.isFinite;

function sma(a,period){let out=empty(a.length);let sum=0;let valid=0;for(let i=0;i<a.length;i++){if(ok(a[i])){sum+=a[i];valid++;}if(i>=period&&ok(a[i-period])){sum-=a[i-period];valid--;}if(i>=period-1&&valid==period)out[i]=sum/period;}return out;}
        function ema(a,period){let out=empty(a.length);let sum=0,value=NaN;let count=0;for(let i=0;i<a.length;i++){if(!ok(a[i])){sum=0;count=0;value=NaN;continue;}if(count<period){sum+=a[i];if(++count==period)value=sum/period;}else value+=(a[i]-value)*2/(period+1);out[i]=value;}return out;}
        function wilder(a,period){let out=empty(a.length);let sum=0,value=NaN;let count=0;for(let i=0;i<a.length;i++){if(!ok(a[i])){sum=0;count=0;value=NaN;continue;}if(count<period){sum+=a[i];if(++count==period)value=sum/period;}else value=(value*(period-1)+a[i])/period;out[i]=value;}return out;}
        function extrema(a,period,high){let out=empty(a.length);for(let i=period-1;i<a.length;i++){let value=high?-Number.MAX_VALUE:Number.MAX_VALUE;let valid=true;for(let j=i-period+1;j<=i;j++){if(!ok(a[j])){valid=false;break;}value=high?Math.max(value,a[j]):Math.min(value,a[j]);}if(valid)out[i]=value;}return out;}
        function rsi(a,period,momentum){let g=empty(a.length),l=empty(a.length);for(let i=momentum;i<a.length;i++){let delta=a[i]-a[i-momentum];g[i]=Math.max(0,delta);l[i]=Math.max(0,-delta);}g=wilder(g,period);l=wilder(l,period);let out=empty(a.length);for(let i=0;i<a.length;i++)if(ok(g[i]))out[i]=l[i]==0?(g[i]==0?50:100):100-100/(1+g[i]/l[i]);return out;}
        function mid(a,b){let out=empty(a.length);for(let i=0;i<a.length;i++)if(ok(a[i])&&ok(b[i]))out[i]=(a[i]+b[i])/2;return out;}
for(let period of [5,20,60,120])put("ma"+period,sma(c,period));put("ema",ema(c,p("ema",20)));
            let bp=p("bb",20);let mean=sma(c,bp),upper=empty(n),lower=empty(n);let multiplier=q("bbdev",2);
            for(let i=bp-1;i<n;i++){let variance=0;for(let j=i-bp+1;j<=i;j++){let d=c[j]-mean[i];variance+=d*d;}let deviation=Math.sqrt(variance/bp)*multiplier;upper[i]=mean[i]+deviation;lower[i]=mean[i]-deviation;}put("bb",upper,mean,lower);
            let envelope=sma(c,p("env",20)),eu=empty(n),el=empty(n);for(let i=0;i<n;i++)if(ok(envelope[i])){eu[i]=envelope[i]*(1+q("envpct",2)/100);el[i]=envelope[i]*(1-q("envpct",2)/100);}put("env",eu,envelope,el);
            put("channel",extrema(h,p("channel",20),true),extrema(l,p("channel",20),false));
            let tp=new Float64Array(n),range=new Float64Array(n),tr=empty(n),ad=new Float64Array(n),obv=new Float64Array(n),intensity=empty(n);let adsum=0,obvsum=0;
            for(let i=0;i<n;i++){tp[i]=(h[i]+l[i]+c[i])/3;range[i]=h[i]-l[i];if(i>0)tr[i]=Math.max(range[i],Math.max(Math.abs(h[i]-c[i-1]),Math.abs(l[i]-c[i-1])));let mf=range[i]==0?0:(2*c[i]-h[i]-l[i])/range[i];intensity[i]=mf*v[i];adsum+=intensity[i];ad[i]=adsum;if(i>0)obvsum+=c[i]>c[i-1]?v[i]:c[i]<c[i-1]?-v[i]:0;obv[i]=obvsum;}
            put("ad",ad);put("obv",obv);put("volume",v,sma(v,p("volma",20)));put("atr",wilder(tr,p("atr",14)));
            let plus=empty(n),minus=empty(n),diPlus=empty(n),diMinus=empty(n),dx=empty(n);let ap=p("adx",14);let pd=0,md=0,ts=0;
            for(let i=1;i<n;i++){let up=h[i]-h[i-1],down=l[i-1]-l[i];plus[i]=up>down&&up>0?up:0;minus[i]=down>up&&down>0?down:0;if(i<ap){pd+=plus[i];md+=minus[i];ts+=tr[i];}else{pd=pd-pd/ap+plus[i];md=md-md/ap+minus[i];ts=ts-ts/ap+tr[i];diPlus[i]=ts==0?0:100*pd/ts;diMinus[i]=ts==0?0:100*md/ts;let sum=diPlus[i]+diMinus[i];dx[i]=sum==0?0:100*Math.abs(diPlus[i]-diMinus[i])/sum;}}let adx=wilder(dx,ap);put("adx",adx);put("dmi",diPlus,diMinus,adx);
            let r=rsi(c,p("rsi",14),1);put("rsi",r);put("rmi",rsi(c,p("rmi",20),p("rmimom",5)));
            let f=ema(c,p("macdfast",12)),s=ema(c,p("macdslow",26)),macd=empty(n);for(let i=0;i<n;i++)if(ok(f[i])&&ok(s[i]))macd[i]=f[i]-s[i];let signal=ema(macd,p("macdsignal",9)),hist=empty(n),ppo=empty(n);for(let i=0;i<n;i++){if(ok(signal[i]))hist[i]=macd[i]-signal[i];if(ok(macd[i])&&s[i]!=0)ppo[i]=100*macd[i]/s[i];}put("macd",macd,signal,hist);put("ppo",ppo);
            let mom=empty(n),roc=empty(n);let mp=p("mom",10),rp=p("roc",12);for(let i=0;i<n;i++){if(i>=mp)mom[i]=c[i]-c[i-mp];if(i>=rp&&c[i-rp]!=0)roc[i]=100*(c[i]/c[i-rp]-1);}put("mom",mom);put("roc",roc);
            let vf=ema(v,p("volfast",5)),vs=ema(v,p("volslow",10)),vo=empty(n),bbp=empty(n),bbw=empty(n),disparity=empty(n);let dm=sma(c,p("disparity",20));
            for(let i=0;i<n;i++){if(ok(vs[i])&&vs[i]!=0)vo[i]=100*(vf[i]/vs[i]-1);if(ok(mean[i])){if(upper[i]>lower[i])bbp[i]=(c[i]-lower[i])/(upper[i]-lower[i]);else bbp[i]=.5;if(mean[i]!=0)bbw[i]=100*(upper[i]-lower[i])/mean[i];}if(ok(dm[i])&&dm[i]!=0)disparity[i]=100*c[i]/dm[i];}put("volosc",vo);put("bbp",bbp);put("bbw",bbw);put("disparity",disparity);
            let sp=p("stoch",14);let hh=extrema(h,sp,true),ll=extrema(l,sp,false),k=empty(n);for(let i=0;i<n;i++)if(ok(hh[i]))k[i]=hh[i]==ll[i]?50:100*(c[i]-ll[i])/(hh[i]-ll[i]);let sk=sma(k,p("stochk",3));put("stoch",sk,sma(sk,p("stochd",3)));
            let rh=extrema(r,p("srsi",14),true),rl=extrema(r,p("srsi",14),false),sr=empty(n);for(let i=0;i<n;i++)if(ok(rh[i]))sr[i]=rh[i]==rl[i]?50:100*(r[i]-rl[i])/(rh[i]-rl[i]);let srk=sma(sr,3);put("srsi",srk,sma(srk,3));
            let wp=p("willr",14);let wh=extrema(h,wp,true),wl=extrema(l,wp,false),wr=empty(n);for(let i=0;i<n;i++)if(ok(wh[i]))wr[i]=wh[i]==wl[i]?-50:-100*(wh[i]-c[i])/(wh[i]-wl[i]);put("willr",wr);
            let ii=sma(intensity,p("intensity",21)),vv=sma(v,p("intensity",21));for(let i=0;i<n;i++)if(ok(ii[i]))ii[i]=vv[i]>0?100*ii[i]/vv[i]:NaN;put("intensity",ii);
            let ae1=ema(ad,3),ae2=ema(ad,10),chaikin=empty(n);for(let i=0;i<n;i++)if(ok(ae2[i]))chaikin[i]=ae1[i]-ae2[i];put("chaikin",chaikin);
            let triple=ema(ema(ema(c,p("trix",15)),p("trix",15)),p("trix",15)),trix=empty(n);for(let i=1;i<n;i++)if(ok(triple[i-1])&&triple[i-1]!=0)trix[i]=100*(triple[i]/triple[i-1]-1);put("trix",trix);
            let cp=p("cci",20);let tm=sma(tp,cp),cci=empty(n);for(let i=cp-1;i<n;i++){let deviation=0;for(let j=i-cp+1;j<=i;j++)deviation+=Math.abs(tp[j]-tm[i]);deviation/=cp;cci[i]=deviation==0?0:(tp[i]-tm[i])/(.015*deviation);}put("cci",cci);
            let mfp=p("mfi",14);let pos=empty(n),neg=empty(n);for(let i=1;i<n;i++){let flow=tp[i]*v[i];pos[i]=tp[i]>tp[i-1]?flow:0;neg[i]=tp[i]<tp[i-1]?flow:0;}pos=sma(pos,mfp);neg=sma(neg,mfp);let mfi=empty(n);for(let i=0;i<n;i++)if(ok(pos[i]))mfi[i]=neg[i]==0?(pos[i]==0?50:100):100-100/(1+pos[i]/neg[i]);put("mfi",mfi);
            let e1=ema(range,9),e2=ema(e1,9),ratio=empty(n);for(let i=0;i<n;i++)if(ok(e2[i])&&e2[i]>0)ratio[i]=e1[i]/e2[i];let mass=sma(ratio,25);for(let i=0;i<n;i++)if(ok(mass[i]))mass[i]*=25;put("mass",mass);
            let tenkan=mid(extrema(h,9,true),extrema(l,9,false)),kijun=mid(extrema(h,26,true),extrema(l,26,false)),spanA=empty(n),spanB=empty(n),chikou=empty(n);let cloudB=mid(extrema(h,52,true),extrema(l,52,false));for(let i=0;i<n;i++){if(i>=26){spanA[i]=(tenkan[i-26]+kijun[i-26])/2;spanB[i]=cloudB[i-26];}if(i+26<n)chikou[i]=c[i+26];}put("ichi",tenkan,kijun,spanA,spanB,chikou);
            let fractHi=empty(n),fractLo=empty(n);for(let i=2;i<n-2;i++){if(h[i]>h[i-1]&&h[i]>h[i-2]&&h[i]>h[i+1]&&h[i]>h[i+2])fractHi[i]=h[i];if(l[i]<l[i-1]&&l[i]<l[i-2]&&l[i]<l[i+1]&&l[i]<l[i+2])fractLo[i]=l[i];}put("fract",fractHi,fractLo);
            let atr=wilder(tr,p("superatr",10)),supertrend=empty(n);let prevUpper=NaN,prevLower=NaN,prevSuper=NaN;for(let i=0;i<n;i++)if(ok(atr[i])){let bu=(h[i]+l[i])/2+q("supermult",3)*atr[i],bl=(h[i]+l[i])/2-q("supermult",3)*atr[i];let u=!ok(prevUpper)||bu<prevUpper||i>0&&c[i-1]>prevUpper?bu:prevUpper;let d=!ok(prevLower)||bl>prevLower||i>0&&c[i-1]<prevLower?bl:prevLower;let up=ok(prevSuper)&&(prevSuper==prevUpper?c[i]>u:c[i]>=d);supertrend[i]=up?d:u;prevUpper=u;prevLower=d;prevSuper=supertrend[i];}put("super",supertrend);
            let sar=empty(n);if(n>=2){let up=h[1]-h[0]>=l[0]-l[1];let af=q("sarstep",.02),step=af,cap=q("sarmax",.2),ep=up?h[0]:l[0],value=up?l[0]:h[0];for(let i=1;i<n;i++){value+=af*(ep-value);if(up){value=Math.min(value,l[i-1]);if(i>1)value=Math.min(value,l[i-2]);if(l[i]<=value){up=false;value=ep;ep=l[i];af=step;}else if(h[i]>ep){ep=h[i];af=Math.min(cap,af+step);}}else{value=Math.max(value,h[i-1]);if(i>1)value=Math.max(value,h[i-2]);if(h[i]>=value){up=true;value=ep;ep=h[i];af=step;}else if(l[i]<ep){ep=l[i];af=Math.min(cap,af+step);}}sar[i]=value;}}put("sar",sar);
            let vwap=empty(n),avwap=empty(n);let sum=0,total=0,asum=0,atotal=0;let day="";for(let i=0;i<n;i++){let stamp=time[i],next=tradeDay(stamp);if(next!==day){sum=0;total=0;day=next;}sum+=tp[i]*v[i];total+=v[i];if(total>0)vwap[i]=sum/total;let epoch=stamp;if(anchor<=0||epoch>=anchor&&epoch>0){asum+=tp[i]*v[i];atotal+=v[i];if(atotal>0)avwap[i]=asum/atotal;}}put("vwap",vwap);put("avwap",avwap);
return plots;
}
const $=s=>document.querySelector(s),post=(type,value={})=>window.webkit.messageHandlers.tzChart.postMessage({type,...value});
const canvas=$('canvas'),g=canvas.getContext('2d'),okNum=Number.isFinite,clamp=(x,a,b)=>Math.max(a,Math.min(b,x));
const defaults=()=>({detail:true,won:true,extremes:true,adjusted:false,log:false,countdown:true,controls:true,flip:false,dates:false,
 on:Object.fromEntries(keys.map((k,i)=>[k,enabled[i]])),cfg:Object.fromEntries(params.map((k,i)=>[k,pvals[i]])),mode:'minute',count:1,range:'1W'});
let opt=defaults(),market='US',ticker='',live=0,fx=0,anchor=0,full=false,started=false,paused=false;
let raw=new Map(),bars=[],plots={},day='',revision=null,before=0,more=false,selected=-1,visible=60,end=0,zoom=1;
let serial=0,inflight=false,timer=0,failures=0,autofill=0,older=false,source='',message='',fallback=false,zone;
const isTick=()=>opt.mode==='tick',isMinute=()=>opt.mode==='minute',asWon=()=>market==='KR'||opt.won&&fx>0;
const getLower=k=>['volume','obv','rsi','macd'].includes(k)||keys.indexOf(k)>=19;
const exchangeCache=new Map();
function exParts(ms){
 if(!exchangeCache.has(ms)){
  if(exchangeCache.size>45000)exchangeCache.clear();
  const d=Object.fromEntries(zone.formatToParts(ms).map(v=>[v.type,v.value]));
  exchangeCache.set(ms,{date:[d.year,d.month,d.day].join('-'),minutes:(+d.hour%24)*60+Number(d.minute)});
 }
 return exchangeCache.get(ms)
}
function tradeDay(ms){return exParts(ms).date}
function millis(x){
 if(typeof x==='number'||/^\d{10,13}$/.test(x))return Number(x)*(Number(x)<1e11?1000:1);
 let d=String(x||'').replace(' ','T').replace(/(\.\d{3})\d+/, '$1');
 if(/^\d{4}-\d\d-\d\d$/.test(d))d+='T00:00:00';
 if(/T/.test(d)&&!/(Z|[+-]\d\d:?\d\d)$/.test(d))d+='+09:00';
 return Date.parse(d)
}
function toBar(v){
 const ms=millis(v.minute_at||v.dt||v.timestamp||v.date),c=+v.close;
 if(!(c>0&&okNum(c)&&ms>0&&ms<8640000000000000))return;
 const o=+v.open||c,adj=+(v.adj_close||v.adjusted_close);
 const id=isTick()?Number(v.archive_index):ms;
 if(!okNum(id))return;
 return {id,ms,o,c,h:Math.max(+v.high||c,o,c),l:Math.min(+v.low||c,o,c),v:Math.max(0,+v.volume||0),adj,
 gap:!!v.gap_before,ticks:v.tick_received??v.tick_count,total:v.tick_count,one:v.tick_count===1&&!!v.complete}
}
// Merge prints with 1m history without counting a trade twice.
const drafts129=new Map();
function ingest129(rows){
 const now=Date.now(),minute=Math.floor(now/60000)*60000;
 let changed=false;
 for(const t of rows||[]){
  const at=millis(t.source_event_ms||t.event_ms||t.timestamp||t.dt);
  const p=Number(String(t.price_usd||t.price||'').replace(/[$,]/g,''));
  const qty=t.streamOnly?0:Number(t.tradeVolume||t.trade_volume||t.trade_size||t.size||t.quantity||t.shares||t.volume||0);
  if(!(at>=minute&&at<minute+60000&&at<=now+3000&&p>0&&okNum(p)&&okNum(qty)&&qty>=0))continue;
  const id=t.event_id||t.eventId||t.trade_id||t.tradeId||[at,p,qty,t.type].join('|');
  const order=Number(t.cumulativeVolume||t.native_trade_order_v2||0);
  let d=drafts129.get(minute);
  if(!d){d={id:minute,ms:minute,o:p,c:p,h:p,l:p,v:0,first:at,last:at,order,ids:new Set()};drafts129.set(minute,d)}
  if(d.ids.has(id))continue;
  d.ids.add(id);changed=true;
  if(at<d.first){d.first=at;d.o=p}
  if(at>d.last||(at===d.last&&order>d.order)){d.c=p;d.last=at;d.order=order}
  d.h=Math.max(p,d.h);d.l=Math.min(p,d.l);d.v+=qty;
 }
 for(const key of drafts129.keys())if(key<minute-240000)drafts129.delete(key);
 return changed
}
function visible129(){
 if(!isMinute()||fallback)return [...raw.values()];
 const all=new Map(raw),now=Date.now();
 for(const [ms,d] of drafts129){
  const b=raw.get(ms);
  if(b&&ms+60000<=now)continue;
  all.set(ms,b?{...b,c:d.c,h:Math.max(b.h,d.h),l:Math.min(b.l,d.l),v:Math.max(b.v,d.v)}:{...d})
 }
 return [...all.values()]
}
function rebuild(){
 const prev=end<bars.length&&end>0?bars[end-1].id:null,mark=bars[selected]?.id;
 let out=[];
 for(let b of visible129().sort((a,b)=>a.id-b.id)){
  if(opt.adjusted&&b.adj>0){let r=b.adj/b.c;b={...b,o:b.o*r,h:b.h*r,l:b.l*r,c:b.adj}}
  if(isMinute()&&opt.count>1){
   let stamp=b.ms-(exParts(b.ms).minutes%opt.count)*60000;
   let prev=out[out.length-1];
   if(prev&&prev.ms===stamp){prev.c=b.c;prev.l=Math.min(prev.l,b.l);prev.h=Math.max(prev.h,b.h);prev.v+=b.v;continue}
   b={...b,ms:stamp,id:stamp}
  }
  out.push(b)
 }
 bars=out;
 selected=mark===undefined?-1:bars.findIndex(x=>x.id===mark);
 end=prev===null?bars.length:bars.findIndex(x=>x.id===prev)+1||bars.length;
 plots=technical(bars,opt.cfg,anchor);paint()
}
function schedule(delay){
 clearTimeout(timer);
 if(!paused&&!document.hidden&&started)timer=setTimeout(()=>load(false),delay)
}
function load(old){
 if(inflight||paused||document.hidden||!started||old&&(!more||!before))return;
 clearTimeout(timer);inflight=true;older=old;
 const q={serial:++serial,mode:fallback?'day':opt.mode,range:fallback?'1D':opt.range,count:opt.count};
 if(old){q.before=before;if(isTick())q.day=day}
 else if(isMinute()&&raw.size&&!fallback)q.after=Math.max(0,Math.max(...raw.keys())-120000);
 post('load',q)
}
function received(packet){
 if(packet.serial!==serial)return;
 inflight=false;
 let data=packet.data;
 if(!data||!Array.isArray(data.candles)){
  if(!older&&isMinute()&&!raw.size&&!fallback&&packet.missing){
   fallback=true;load(false);return
  }
  failures++;message='차트 조회 실패 · 다시 시도 중';paint();schedule(Math.min(60000,3000*Math.pow(2,Math.min(failures,5))));return
 }
 failures=0;
 if(isTick()&&((day&&day!==data.day)||(revision!=null&&data.revision!==revision))){
  raw.clear();bars=[];selected=-1;end=0;before=0
 }
 if(isTick()){revision=data.revision;day=data.day||''}
 if(!isTick()&&!isMinute()||fallback)raw.clear();
 let count=raw.size,changed=false;
 for(const v of data.candles){
  const b=toBar(v);if(!b)continue;
  if(isMinute()&&!fallback){
   b.ms=b.id=Math.floor(b.ms/60000)*60000;
   if(b.ms>Date.now())continue;
  }
  const prev=raw.get(b.id);
  if(!prev||Object.keys(b).some(k=>!Object.is(b[k],prev[k]))){raw.set(b.id,b);changed=true}
 }
 if(isTick()){before=raw.size?Math.min(...raw.keys()):0;more=before>0}
 else if(isMinute()&&!fallback){
  if(!before||older){before=Number(data.before)||(raw.size?Math.min(...raw.keys()):0);more=!!(data.has_more||data.provider_more)}
  else if(data.provider_more)more=true;
 }
 if(older&&raw.size===count&&!data.provider_more)more=false;
 source=String(data.source||(isTick()?'서버 저장 실제 체결':isMinute()?'서버 저장 1분봉':'일봉'));
 if(fallback)source+=' · 기본 차트';
 message=raw.size?'':data.loading?'과거 차트를 불러오는 중…':isTick()?'저장된 체결을 기다리고 있습니다':'표시할 봉이 없습니다';
 if(changed||!raw.size||isMinute()&&drafts129.size||!isMinute()&&!isTick())rebuild();else paint();
 if(more&&before&&raw.size>count&&bars.length<120&&autofill<5){
  autofill++;timer=setTimeout(()=>load(true),500)
 }else schedule(isTick()?1000:isMinute()&&!fallback?3000:30000)
}
function pick(mode,count,range){
 opt.mode=mode;opt.count=count;opt.range=range;
 if(isTick())opt.detail=true;
 raw.clear();bars=[];plots={};selected=-1;visible=60;end=0;zoom=1;
 day='';revision=null;more=false;before=0;autofill=0;fallback=false;
 failures=0;serial++;inflight=false;source='';message='데이터를 불러오는 중…';
 clearTimeout(timer);save();hide();paint();load(false)
}
function save(){post('save',{settings:JSON.stringify(opt),anchor})}
window.tzReceive=function(m){
 if(m.type==='data')return received(m);
 if(m.type==='init'){
  ticker=m.ticker;market=m.market;anchor=+m.anchor||0;
  zone=new Intl.DateTimeFormat('en-US',{timeZone:market==='KR'?'Asia/Seoul':'America/New_York',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
  try{const x=JSON.parse(m.settings);opt={...defaults(),...x,on:{...defaults().on,...x.on},cfg:{...defaults().cfg,...x.cfg}}}catch(e){}
  started=true;message='데이터를 불러오는 중…';
 }
 if(m.type==='init'||m.type==='quote'){
  live=+m.price||0;fx=+m.fx||0;paused=!m.active;
  if(!paused&&ingest129(m.prints)&&isMinute()&&!fallback){
   message='';rebuild()
  }
  if(paused)clearTimeout(timer);
  else if(!inflight&&(!timer||m.type==='init'||m.resume))load(false)
 }
 if(m.type==='expand')full=m.full;
 paint()
};
document.addEventListener('visibilitychange',()=>{clearTimeout(timer);if(!document.hidden)load(false)});
window.addEventListener('resize',()=>paint());
setInterval(()=>{if(started&&!paused&&!document.hidden&&opt.countdown&&isMinute()&&bars.length&&end===bars.length)paint()},1000);

const palette=['#21be85','#ef5786','#f2a63a','#a85eeb','#40a4e2'],grid='#2b2b32',muted='#90909b';
const ink=(k,j=0)=>palette[Math.abs(([...k].reduce((n,v)=>(Math.imul(31,n)+v.charCodeAt(0))|0,0)+j)|0)%5];
const pretty=n=>!okNum(n)?'–':Math.abs(n)>=1e6?(n/1e6).toFixed(2)+'M':Math.abs(n)>=1e4?(n/1e3).toFixed(1)+'K':n.toFixed(2);
const price=n=>asWon()?Math.round(n*(market==='US'?fx:1)).toLocaleString('en-US'):'$'+n.toFixed(n>=1?2:4);
const stamp=ms=>new Date(ms+32400000).toISOString().slice(5,19).replace('T',' ').replace('-','/');
const label=k=>labels[keys.indexOf(k)];
function line(x,y,x2,y2,c){g.strokeStyle=c;g.lineWidth=1;g.beginPath();g.moveTo(x,y);g.lineTo(x2,y2);g.stroke()}
function box(x,y,w,h,c){g.fillStyle=c;g.fillRect(x,y,w,h)}
function txt(s,x,y,color,size=10,width=1000){g.fillStyle=color;g.font=size+'px -apple-system,system-ui,sans-serif';g.fillText(s,x,y,width)}
let bounds={},lastHeight=0;
function paint(){
 if(!started)return;
 let lower=keys.filter(k=>getLower(k)&&opt.on[k]&&(opt.detail||k==='volume'));
 let upper=keys.filter(k=>!getLower(k)&&opt.on[k]&&(opt.detail||k==='ma5'||k==='ma20'));
 $('#detail').textContent=(opt.detail?'✓ ':'')+'자세한 차트';
 $('#money').hidden=market==='KR';$('#money').textContent=asWon()?'원':'$';
 $('#expand').textContent=full?'×':'⤢';$('nav').hidden=!opt.controls;
 $('#interval').textContent=(isTick()?opt.count+'틱':isMinute()?opt.count+'분':'일봉')+' ▾';
 document.querySelectorAll('[data-r]').forEach(b=>b.classList.toggle('chosen',opt.mode==='day'&&opt.range===b.dataset.r));
 $('#source').textContent=ticker+' · '+(source||'차트')+(bars.length?' · '+bars.length.toLocaleString()+'개 봉':'');
 $('#foot').textContent=message||(selected>=0&&bars[selected]?stamp(bars[selected].ms)+' KST · 거래량 '+bars[selected].v.toLocaleString():'두 손가락 확대 · 좌우 이동 · 길게 눌러 VWAP 기준 지정');
 const W=canvas.clientWidth;
 if(W<40)return;
 let main=opt.detail?360:300-96*lower.length;
 if(full)main=Math.max(224,innerHeight-186-lower.length*96);
 const H=main+lower.length*96,ratio=Math.min(3,devicePixelRatio||1,Math.sqrt(14000000/(W*H)));
 if(canvas.width!==Math.round(W*ratio)||canvas.height!==Math.round(H*ratio)){
  canvas.width=Math.round(W*ratio);canvas.height=Math.round(H*ratio);canvas.style.height=H+'px'
 }
 const height=$('main').offsetHeight;
 if(!full&&lastHeight!==height){lastHeight=height;post('height',{height})}
 g.setTransform(ratio,0,0,ratio,0,0);box(0,0,W,H,'#16161b');
 if(!bars.length){txt(message||'데이터를 불러오는 중…',10,main/2,muted,13,W-20);return}
 end=clamp(end,Math.min(bars.length,visible),bars.length);
 const start=Math.max(0,end-visible),count=end-start,b=bars[end-1],idx=selected>=start&&selected<end?selected:end-1;
 const L=6,T=38,B=main-30,up=opt.flip?'#27be88':'#f33f59',dn=opt.flip?'#f33f59':'#4588f2';
 let low=start,high=start;
 for(let i=start;i<end;i++){if(bars[i].h>bars[high].h)high=i;if(bars[i].l<bars[low].l)low=i}
 const last=end===bars.length&&live>0&&!isTick()&&!opt.adjusted?live:b.c;
 let lo=Math.min(last,bars[low].l),hi=Math.max(last,bars[high].h);
 const log=opt.log&&lo>0,f=log?Math.log:x=>x,rev=log?Math.exp:x=>x;
 let mid=(f(lo)+f(hi))/2,span=Math.max(f(hi)-f(lo),log?.005:Math.max(1e-6,Math.abs(hi)*.005))*1.12/zoom;
 lo=mid-span/2;hi=mid+span/2;g.font='10px -apple-system,system-ui,sans-serif';
 const R=W-Math.min(W*.36,Math.max(66,g.measureText(price(rev(hi))).width+12,g.measureText(price(rev(lo))).width+12));
 const step=(R-L)/count,x=i=>L+(i-start+.5)*step,y=p=>B-(f(p)-lo)*(B-T)/span;
 bounds={R,L,T,B,H,step,start,count};$('#axis').style.width=(W-R)+'px';
 for(let i=0;i<=4;i++){let yy=T+(B-T)*i/4;line(L,yy,R,yy,grid);txt(price(rev(hi-span*i/4)),R+5,yy+4,muted,10,W-R-7)}
 for(let i=0;i<4;i++){
  let xx=L+(R-L)*i/3,t=stamp(bars[start+Math.round((count-1)*i/3)].ms);
  line(xx,T,xx,H-30,grid);txt(opt.mode==='day'?t.slice(0,5):t.slice(6,isTick()?14:11),clamp(xx-16,L,R-38),H-10,muted,9)
 }
 let pos=L;
 for(let k of upper){if(k==='profile'||pos+50>R)continue;let s=label(k);txt(s,pos,16,ink(k),9);pos+=g.measureText(s).width+10}
 function path(values,Y,col,dots){
  g.beginPath();g.strokeStyle=col;g.lineWidth=1.15;let ready=false;
  for(let i=start;i<end;i++){
   let yy=Y(values[i]);if(!okNum(yy)){ready=false;continue}
   if(dots){box(x(i)-1.5,yy-1.5,3,3,col);continue}
   if(ready&&!bars[i].gap)g.lineTo(x(i),yy);else g.moveTo(x(i),yy);ready=true
  }g.stroke()
 }
 g.save();g.beginPath();g.rect(L,T,R-L,B-T);g.clip();
 for(let i=start;i<end;i++){
  let a=bars[i],xx=x(i)-step/2;
  if(a.gap){line(xx,T,xx,B,'#d89739');txt('수집 공백',xx+2,T+10,'#d89739',8)}
  else if(opt.dates&&i>start&&tradeDay(a.ms)!==tradeDay(bars[i-1].ms))line(xx,T,xx,B,'#585866')
 }
 if(upper.includes('profile')){
  let vol=Array(24).fill(0),mn=bars[low].l,sp=Math.max(bars[high].h-mn,1e-9)/24;
  for(let i=start;i<end;i++){let a=bars[i];vol[clamp(Math.floor(((a.h+a.l+a.c)/3-mn)/sp),0,23)]+=a.v}
  const max=Math.max(1,...vol);
  vol.forEach((v,i)=>{let yy=y(mn+sp*i);box(L,yy,(R-L)*.55*v/max,y(mn+sp*(i+1))-yy,'#428cdb44')})
 }
 if(upper.includes('ichi')){
  const [,,a,d]=plots.ichi;
  for(let i=start+1;i<end;i++)if([a[i-1],d[i-1],a[i],d[i]].every(okNum)){
   g.beginPath();g.moveTo(x(i-1),y(a[i-1]));g.lineTo(x(i),y(a[i]));g.lineTo(x(i),y(d[i]));g.lineTo(x(i-1),y(d[i-1]));g.closePath();g.fillStyle=(a[i]>d[i]?up:dn)+'33';g.fill()
  }
 }
 if(opt.detail)for(let i=start;i<end;i++){
  let a=bars[i],o=a.one&&!a.gap&&i?bars[i-1].c:a.o,col=a.c>=o?up:dn,w=Math.max(1,step*.66);
  if(!a.one)line(x(i),y(a.h),x(i),y(a.l),col);
  box(x(i)-w/2,Math.min(y(a.c),y(o)),w,Math.max(1,Math.abs(y(a.c)-y(o))),col)
 }
 else path(bars.map(v=>v.c),y,'#398ff8');
 for(const k of upper)(plots[k]||[]).forEach((v,j)=>path(v,y,ink(k,j),k==='sar'||k==='fract'));
 const accent=b.c>=b.o?up:dn;
 line(L,y(last),R,y(last),accent);
 if(selected>=start&&selected<end){
  line(x(idx),T,x(idx),B,'#ddd');line(L,y(bars[idx].c),R,y(bars[idx].c),muted)
 }
 g.restore();let by=clamp(y(last),T+10,B-10);
 box(R,by-10,W-R,20,accent);txt(price(last),R+4,by+4,'white',10,W-R-6);
 if(opt.extremes)for(let i of [high,low]){
  let v=i===high?bars[i].h:bars[i].l;
  if(y(v)>=T&&y(v)<=B)txt((i===high?'고 ':'저 ')+price(v),clamp(x(i),L,R-62),clamp(y(v)+(i===high?-4:11),T+9,B),i===high?up:dn,9)
 }
 if(selected>=start&&selected<end){
  const a=bars[idx];txt('시 '+price(a.o)+'  고 '+price(a.h)+'  저 '+price(a.l)+'  종 '+price(a.c),L,31,'#ccc',9,W-10)
 }
 if(opt.countdown&&end===bars.length&&opt.mode!=='day'){
  const left=Math.max(0,Math.ceil((b.ms+opt.count*60000-Date.now())/1000));
  txt(isTick()?(b.ticks??0)+'/'+(b.total||opt.count)+'틱':String(Math.floor(left/60)).padStart(2,'0')+':'+String(left%60).padStart(2,'0'),R+4,16,muted,10)
 }
 lower.forEach((k,m)=>{
  const series=plots[k],panel=B+m*96,t=panel+20,bottom=panel+86;
  let min=Infinity,max=-Infinity;
  for(let a of series)for(let i=start;i<end;i++)if(okNum(a[i])){min=Math.min(min,a[i]);max=Math.max(max,a[i])}
  if(!okNum(min)){min=0;max=1}
  if(['rsi','rmi','mfi','stoch','srsi'].includes(k)){min=0;max=100}
  else if(k==='willr'){min=-100;max=0}
  else if(k==='volume'){min=0;max=Math.max(max,1)}
  else if(['macd','mom','roc','ppo','chaikin','trix','intensity','volosc'].includes(k)){min=Math.min(0,min);max=Math.max(0,max)}
  if(min===max){min--;max++}
  const Y=v=>bottom-(v-min)*(bottom-t)/(max-min);
  line(L,panel,R,panel,grid);txt(label(k)+'  '+pretty(series[0][idx]),L,panel+13,ink(k),9);
  txt(pretty(max),R+4,t+5,muted,9);txt(pretty(min),R+4,bottom,muted,9);
  if(max===100&&min===0)for(let v of [30,70])line(L,Y(v),R,Y(v),'#454553');
  if(min<0&&max>0)line(L,Y(0),R,Y(0),'#454553');
  series.forEach((a,j)=>{
   if((k==='volume'&&j===0)||(k==='macd'&&j===2)){
    for(let i=start;i<end;i++)if(okNum(a[i])){
     let pos=k==='volume'?bars[i].c>=bars[i].o:a[i]>=0;
     box(x(i)-step*.33,Math.min(Y(a[i]),Y(0)),Math.max(1,step*.66),Math.abs(Y(a[i])-Y(0)),pos?up:dn)
    }
   }else path(a,Y,ink(k,j))
  })
 })
}

function add(tag,parent,txt=''){let e=document.createElement(tag);e.textContent=txt;parent.appendChild(e);return e}
function btn(parent,label,active,fn){let b=add('button',parent,label);b.classList.toggle('chosen',active);b.onclick=fn;return b}
function hide(){$('#shade').hidden=true}
function sheet(title,settings){
 $('h3').textContent=title;$('#list').replaceChildren();$('#tabs').replaceChildren();
 $('footer').hidden=!settings;$('#shade').hidden=false;
}
$('#dismiss').onclick=hide;
$('#shade').onclick=e=>{if(e.target===$('#shade'))hide()};
$('#interval').onclick=()=>{
 sheet('봉 간격',false);
 for(const [mode,periods,name] of [['minute',[1,3,5,10,30,60,120,240],'분'],['tick',[1,10,30,60,120],'틱']]){
  add('h4',$('#list'),name+'봉');let row=add('div',$('#list'));row.className='choices';
  for(let n of periods)btn(row,n+name,opt.mode===mode&&opt.count===n,()=>pick(mode,n,opt.range))
 }
};
document.querySelectorAll('[data-r]').forEach(b=>b.onclick=()=>pick('day',1,b.dataset.r));
const sets={bb:'bb bbdev',bbp:'bb bbdev',bbw:'bb bbdev',volume:'volma',macd:'macdfast macdslow macdsignal',ppo:'macdfast macdslow macdsignal',super:'superatr supermult',env:'env envpct',sar:'sarstep sarmax',volosc:'volfast volslow',stoch:'stoch stochk stochd',dmi:'adx',rmi:'rmi rmimom'};
const desc={bbdev:'표준편차',envpct:'폭 %',volma:'평균 기간',macdfast:'단기',macdslow:'장기',macdsignal:'시그널',superatr:'ATR',supermult:'배수',sarstep:'가속',sarmax:'최대',volfast:'단기',volslow:'장기',stochk:'K',stochd:'D',rmimom:'모멘텀'};
const general={extremes:'고가 · 저가 표시',adjusted:'수정주가 적용 (제공 시)',log:'로그 눈금',countdown:'봉 마감 카운트',controls:'이동 버튼 표시',flip:'상승 녹색 · 하락 빨강',dates:'거래일 구분선'};
let draft;
function settings(tab){
 sheet('차트 설정',true);
 ['주 지표','보조 지표','일반'].forEach((t,i)=>btn($('#tabs'),t,tab===i,()=>settings(i)));
 let list=$('#list');
 for(let k of tab===2?Object.keys(general):keys.filter(x=>getLower(x)===(tab===1))){
  let target=tab===2?draft:draft.on,row=add('label',list),c=add('input',row);
  c.type='checkbox';c.checked=target[k];add('span',row,tab===2?general[k]:label(k));
  let group=(sets[k]||(params.includes(k)?k:'')).split(' ').filter(Boolean);
  let div=add('div',list);div.className='settings';div.hidden=!target[k]||!group.length;
  c.onchange=()=>{target[k]=c.checked;div.hidden=!c.checked||!group.length};
  for(let name of group){
   const span=add('span',div);add('small',span,desc[name]||'기간');
   let el=add('input',span),fraction=['sarstep','sarmax','bbdev','supermult','envpct'].includes(name);
   el.type='number';el.step=fraction?.01:1;el.min=fraction?.01:2;el.max=300;el.value=draft.cfg[name];
   el.onchange=()=>{let val=Number(el.value)||draft.cfg[name];el.value=draft.cfg[name]=clamp(fraction?val:Math.round(val),+el.min,+el.max)}
  }
 }
 list.scrollTop=0
}
$('#prefs').onclick=()=>{draft=JSON.parse(JSON.stringify(opt));settings(0)};
$('#reset').onclick=()=>{draft={...defaults(),mode:opt.mode,count:opt.count,range:opt.range,detail:opt.detail,won:opt.won};settings(0)};
$('#apply').onclick=()=>{opt=draft;hide();save();rebuild()};
$('#money').onclick=()=>{opt.won=!opt.won;save();paint()};
$('#detail').onclick=()=>{opt.detail=!opt.detail;if(isTick())pick('minute',1,opt.range);else{save();paint()}};
$('#expand').onclick=()=>post('expand',{full:!full});
function move(e){
 end=clamp(e,Math.min(visible,bars.length),bars.length);selected=-1;
 if(end<=visible+3&&more&&!failures)load(true);
 paint()
}
function reset(){zoom=1;visible=60;move(bars.length)}
$('#auto').onclick=reset;$('#latest').onclick=()=>move(bars.length);
$('#left').onclick=()=>move(end-Math.max(1,Math.round(visible/3)));$('#right').onclick=()=>move(end+Math.max(1,Math.round(visible/3)));
let points=new Map(),startGesture,hold,lastTap=0;
function distance(){let [a,b]=Array.from(points.values());return Math.hypot(a.x-b.x,a.y-b.y)}
function target(x){return clamp(bounds.start+Math.floor((x-bounds.L)/bounds.step),bounds.start,end-1)}
function point(e){const r=canvas.getBoundingClientRect();return {x:e.clientX-r.left,y:e.clientY-r.top}}
function scaleX(factor){
 let a=startGesture;
 visible=clamp(Math.round(a.visible/Math.max(.01,factor)),12,Math.max(12,bars.length));
 move(a.end===bars.length?a.end:a.end+Math.round((visible-a.visible)*(1-a.pivot)))
}
$('#axis').onpointerdown=canvas.onpointerdown=e=>{
 if(!bars.length)return;
 let p=point(e);points.set(e.pointerId,p);canvas.setPointerCapture(e.pointerId);clearTimeout(hold);
 const action=points.size>1?'pinch':p.x>=bounds.R?'price':p.y>=bounds.H-30?'time':'pan';
 startGesture={...p,action,visible:Math.min(visible,bars.length),end,zoom,step:bounds.step,pivot:clamp((p.x-bounds.L)/(bounds.R-bounds.L),0,1),dist:points.size>1?Math.max(1,distance()):1};
 if(action==='pan')hold=setTimeout(()=>{
  selected=target(p.x);if(!bars[selected])return;
  startGesture.moved=true;anchor=bars[selected].ms;opt.on.avwap=true;opt.detail=true;save();rebuild()
 },650)
};
canvas.onpointermove=e=>{
 if(!points.has(e.pointerId)||!startGesture)return;
 let p=point(e);points.set(e.pointerId,p);let a=startGesture,dx=p.x-a.x,dy=p.y-a.y;
 if(!a.moved&&Math.hypot(dx,dy)<4)return;
 a.moved=true;clearTimeout(hold);
 if(points.size===2)scaleX(distance()/a.dist);
 else if(a.action==='time')scaleX(Math.exp(dx/160));
 else if(a.action==='price'){zoom=clamp(a.zoom*Math.exp(-dy/160),.25,10);paint()}
 else if(a.action==='pan')move(a.end-Math.round(dx/a.step))
};
canvas.onpointerup=e=>{
 if(!points.has(e.pointerId))return;
 let a=startGesture;clearTimeout(hold);points.delete(e.pointerId);
 if(!points.size&&a&&!a.moved&&a.action!=='pinch'){
  if(Date.now()-lastTap<290){reset();lastTap=0}
  else{lastTap=Date.now();selected=target(a.x);paint()}
 }
 if(!points.size)startGesture=null
};
canvas.onpointercancel=()=>{points.clear();startGesture=null;clearTimeout(hold)};
post('ready');

</script></body></html>

"""####


private struct PopularScreen: View {
    @ObservedObject var store: StockStore
    private let kinds = [("rise", "급상승"), ("fall", "급하락"), ("popular", "인기"), ("volume", "거래량"), ("dollar", "거래대금")]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("인기").font(.title2.bold()); Spacer(); Chip(title: "↻ 새로고침", selected: false) { Task { await store.loadRankings() } } }
            Text(store.rankingKind == "popular" ? "토스증권 공개 순위" : "서버 집계 순위")
                .font(.caption).foregroundStyle(Theme.sub)
            ScrollView(.horizontal, showsIndicators: false) { HStack {
                ForEach(kinds, id: \.0) { pair in
                    Chip(title: pair.1, selected: pair.0 == store.rankingKind) { store.rankingKind = pair.0; Task { await store.loadRankings() } }
                }
            }}
            if store.ranking.rows("rows").isEmpty { Text(store.ranking.string("error", "순위를 불러오는 중…")).foregroundStyle(Theme.sub).padding(30) }
            ForEach(Array(store.ranking.rows("rows").enumerated()), id: \.offset) { pair in
                let index = pair.offset, row = pair.element
                Button { store.open(["market": "US", "code": row.string("symbol"), "name": row.string("name", row.string("symbol"))]) } label: {
                    Card { HStack(spacing: 10) {
                        Text(row.string("rank", String(index + 1))).font(.caption).frame(width: 25)
                        VStack(alignment: .leading) { Text(row.string("symbol")).font(.headline); Text(row.string("name")).font(.caption).foregroundStyle(Theme.sub) }
                        Spacer()
                        Text(store.rankingKind == "volume" ? row.string("volume") + "주" :
                             store.rankingKind == "dollar" ? row.string("dollar_volume") :
                             row.flag("has_pct_change") ? pct(row.number("pct_change")) : "인기")
                            .font(.caption.bold()).foregroundStyle(row.number("pct_change") >= 0 ? Theme.red : Theme.blue)
                    }}
                }.buttonStyle(.plain)
            }
        }
    }
}
private struct StockInfoScreen: View {
    @ObservedObject var store: StockStore
    @State private var selectedEvent: [String: Any]?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("종목정보").font(.title2.bold())
            Card { VStack(alignment: .leading, spacing: 9) {
                Text(store.name + " · " + store.code).font(.headline)
                Text(store.stockInfo.string("description", store.stockInfo.string("summary", "종목 정보를 불러오는 중…")))
                    .font(.caption).foregroundStyle(Theme.sub)
                ForEach(["sector", "industry", "market_cap", "exchange"], id: \.self) { key in
                    if !store.stockInfo.string(key).isEmpty {
                        HStack { Text(key).foregroundStyle(Theme.sub); Spacer(); Text(store.stockInfo.string(key)) }.font(.caption)
                    }
                }
            }}
            if !store.surge.isEmpty { Card { VStack(alignment: .leading) {
                Text("AI 분석").font(.headline)
                Text(store.surge.string("summary", store.surge.string("message", "분석을 불러오는 중…"))).font(.caption)
            }}}
            if !store.priceZone.isEmpty { Card { VStack(alignment: .leading) {
                Text("예상 가격 구간").font(.headline)
                Text(store.priceZone.flag("locked") ? "저장된 가격 구간" : "저장된 가격 구간이 없습니다.").font(.caption)
            }}}
            HStack { Chip(title: "뉴스", selected: store.eventKind == "news") { store.eventKind = "news"; store.eventLimit = 3; Task { await store.loadEvents() } }
                Chip(title: "공시", selected: store.eventKind == "filings") { store.eventKind = "filings"; store.eventLimit = 3; Task { await store.loadEvents() } }
                Spacer(); Chip(title: "↻", selected: false) { Task { await store.loadEvents() } } }
            if store.events.rows("items").isEmpty { Text(store.events.string("message", "목록을 불러오는 중…")).font(.caption).foregroundStyle(Theme.sub).padding() }
            ForEach(Array(store.events.rows("items").enumerated()), id: \.offset) { pair in
                let item = pair.element
                Button { selectedEvent = item } label: {
                    Card { VStack(alignment: .leading, spacing: 6) {
                        Text(item.string("title_ko", item.string("title", "제목 없음"))).font(.subheadline.bold()).multilineTextAlignment(.leading)
                        Text(item.string("published_at") + " · " + item.string("source")).font(.caption2).foregroundStyle(Theme.sub)
                    }}
                }.buttonStyle(.plain)
            }
            if store.events.flag("has_more") { Chip(title: "더 보기  ›", selected: false) { store.eventLimit = min(60, store.eventLimit + 10); Task { await store.loadEvents() } } }
        }.sheet(item: Binding(get: { selectedEvent.map { EventItem(payload: $0) } }, set: { selectedEvent = $0?.payload })) { item in
            EventScreen(store: store, item: item.payload, kind: store.eventKind)
        }
    }
}
private struct EventItem: Identifiable { let payload: [String: Any]; var id: String { payload.string("id", payload.string("url")) } }
private struct EventScreen: View {
    @ObservedObject var store: StockStore
    let item: [String: Any]
    let kind: String
    @State private var detail: [String: Any] = [:]
    @Environment(\.openURL) private var openURL
    var body: some View {
        NavigationStack { ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(item.string("source")).foregroundStyle(Theme.blue).font(.caption.bold())
                Text(detail.string("title_ko", item.string("title_ko", item.string("title")))).font(.title2.bold())
                Text(item.string("published_at")).font(.caption).foregroundStyle(Theme.sub)
                Divider()
                Text(detail.string("summary_method", "내용 확인 중…")).foregroundStyle(Theme.blue)
                Text(detail.string("summary", "기사·공시 본문을 확인하고 요약하고 있습니다."))
                if let url = URL(string: item.string("url")), url.scheme == "https" {
                    Button("원문 보기  ↗") { openURL(url) }.padding()
                }
            }.padding(20)
        }.background(Theme.bg).navigationTitle(store.name).navigationBarTitleDisplayMode(.inline) }
        .task {
            guard !item.string("id").isEmpty else { return }
            if let data = try? await API.call("/api/native/stock-event-detail?" + query(["market": store.market, "code": store.code,
                     "name": store.name, "kind": kind, "id": item.string("id")])) { detail = data }
        }.preferredColorScheme(.dark)
    }
}
private struct CommunityScreen: View {
    @ObservedObject var store: StockStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("커뮤니티").font(.title2.bold()); Spacer(); Chip(title: "↻", selected: false) { Task { await store.loadCommunity() } } }
            HStack { Chip(title: "인기", selected: store.communitySort == "popular") { store.communitySort = "popular"; Task { await store.loadCommunity() } }
                Chip(title: "최신", selected: store.communitySort == "recent") { store.communitySort = "recent"; Task { await store.loadCommunity() } } }
            if store.community.rows("comments").isEmpty { Text(store.community.string("error", "공개 커뮤니티 글을 불러오는 중…")).font(.caption).foregroundStyle(Theme.sub).padding() }
            ForEach(Array(store.community.rows("comments").enumerated()), id: \.offset) { pair in
                let item = pair.element
                CommunityPost(item: item)
            }
        }
    }
}
private struct CommunityPost: View {
    let item: [String: Any]
    @State private var expanded = false
    @State private var replies: [[String: Any]] = []
    @State private var cursor = ""
    @State private var note = ""
    @Environment(\.openURL) private var openURL
    var body: some View {
        Card { VStack(alignment: .leading, spacing: 9) {
            Text(item.string("nickname", item.string("author", "익명"))).font(.caption.bold())
            Text(item.string("content", item.string("text", item.string("body")))).font(.subheadline)
            HStack {
                Text(item.string("created_at", item.string("timestamp"))).font(.caption2).foregroundStyle(Theme.sub)
                Spacer()
                Button("댓글 보기") { expanded.toggle(); if expanded { Task { await load(false) } } }.font(.caption)
            }
            if expanded {
                Divider()
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(Theme.sub) }
                ForEach(Array(replies.enumerated()), id: \.offset) { pair in
                let reply = pair.element
                    VStack(alignment: .leading) { Text(reply.string("nickname", reply.string("author", "익명"))).font(.caption.bold())
                        Text(reply.string("content", reply.string("text"))).font(.caption) }.padding(.vertical, 4)
                }
                HStack { Button("다시 불러오기") { Task { await load(false) } }
                    if !cursor.isEmpty { Button("댓글 더 보기") { Task { await load(true) } } } }.font(.caption)
                Button("원문에서 댓글 보기 ↗") {
                    if let url = URL(string: "https://www.tossinvest.com/community/posts/" + item.string("id")) { openURL(url) }
                }.font(.caption)
            }
        }}
    }
    private func load(_ next: Bool) async {
        let id = item.string("id", item.string("comment_id"))
        guard !id.isEmpty else { note = "댓글 ID가 없습니다."; return }
        do {
            var params = ["comment_id": id]
            if next && !cursor.isEmpty { params["cursor"] = cursor }
            let data = try await API.call("/api/community-replies?" + query(params))
            let rows = data.rows("replies")
            replies = next ? replies + rows : rows
            cursor = data.string("next_cursor", data.string("cursor"))
            note = rows.isEmpty ? "댓글이 없습니다." : ""
        } catch { note = error.localizedDescription }
    }
}
private struct AccountScreen: View {
    @ObservedObject var store: StockStore
    @State private var pendingCancel = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("내 투자").font(.title2.bold()); Spacer(); Chip(title: "↻", selected: false) { Task { await store.loadAccount() } } }
            HStack { Chip(title: "미국", selected: store.accountMarket == "US") { store.accountMarket = "US"; Task { await store.loadAccount() } }
                Chip(title: "한국", selected: store.accountMarket == "KR") { store.accountMarket = "KR"; Task { await store.loadAccount() } } }
            Card { VStack(alignment: .leading, spacing: 8) {
                Text("총자산  " + money(store.account.number(store.accountMarket == "KR" ? "equity_krw" : "equity_usd"), kr: store.accountMarket == "KR")).font(.headline)
                Text("주문 가능  " + money(store.account.number(store.accountMarket == "KR" ? "available_cash_krw" : "available_cash_usd"), kr: store.accountMarket == "KR"))
                Text("누적 손익  " + pct(store.account.number("total_pnl_pct"))).foregroundStyle(store.account.number("total_pnl_pct") >= 0 ? Theme.red : Theme.blue)
            }.font(.caption) }
            section("보유 종목", store.account.rows("positions")) { row in
                Text(row.string("name", row.string("ticker", row.string("code"))))
                Text("\(row.string("qty"))주 · 평가손익 \(pct(row.number("unrealized_pnl_pct")))").font(.caption).foregroundStyle(Theme.sub)
            }
            section("예약 주문", store.account.rows("pending_orders")) { row in
                Text("\(row.string("name")) · \(row.string("side")) · \(row.string("qty"))주")
                Button("예약 취소") { pendingCancel = row.string("id") }.font(.caption).foregroundStyle(Theme.yellow)
            }
            section("최근 모의 체결", store.account.rows("trades")) { row in
                Text("\(row.string("name")) · \(row.string("side")) · \(row.string("qty"))주")
            }
        }.confirmationDialog("예약 주문 취소", isPresented: Binding(get: { !pendingCancel.isEmpty }, set: { if !$0 { pendingCancel = "" } })) {
            Button("취소하기", role: .destructive) { let id = pendingCancel; pendingCancel = ""; Task { await store.cancelPending(id) } }
        }
    }
    private func section<Content: View>(_ title: String, _ rows: [[String: Any]], @ViewBuilder content: @escaping ([String: Any]) -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline)
            if rows.isEmpty { Text("내역이 없습니다.").font(.caption).foregroundStyle(Theme.sub) }
            ForEach(Array(rows.enumerated()), id: \.offset) { pair in
                let row = pair.element
                Card { VStack(alignment: .leading) { content(row) } }
            }
        }
    }
}
private struct SearchScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var results: [[String: Any]] = []
    @State private var state = "이름이나 티커를 입력하세요."
    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack { Image(systemName: "magnifyingglass")
                    TextField("종목명 또는 종목 코드", text: $input).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .submitLabel(.search).onSubmit { exact() }
                    if !input.isEmpty { Button("×") { input = "" } }
                }.padding(13).background(Theme.panel2, in: RoundedRectangle(cornerRadius: 14))
                Text(state).font(.caption).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
                ScrollView { LazyVStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.offset) { pair in
                let item = pair.element
                        Button { store.open(item); dismiss() } label: {
                            HStack(spacing: 14) {
                                Text(String(item.string("code").prefix(1))).font(.headline).frame(width: 48, height: 48).background(Theme.panel2, in: Circle())
                                VStack(alignment: .leading) {
                                    Text(item.string("name")).font(.system(size: 16, weight: .bold))
                                    Text(item.string("code") + " · " + (item.string("market") == "KR" ? "🇰🇷 한국" : "🇺🇸 미국"))
                                        .font(.caption).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                            }.frame(height: 73)
                        }.buttonStyle(.plain)
                        Divider().overlay(Theme.border)
                    }
                }}
            }.padding(18).background(Theme.bg).navigationTitle("종목 검색").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("닫기") { dismiss() } }
        }.preferredColorScheme(.dark)
            .task(id: input) {
                let q = input.trimmingCharacters(in: .whitespacesAndNewlines)
                results = []
                guard !q.isEmpty else { state = "이름이나 티커를 입력하세요."; return }
                state = "검색 중…"
                try? await Task.sleep(nanoseconds: 320_000_000)
                guard !Task.isCancelled else { return }
                do {
                    let data = try await API.call("/api/app-symbol-search?" + query(["q": q]))
                    guard !Task.isCancelled else { return }
                    results = data.rows("rows")
                    state = results.isEmpty ? data.string("error", "검색 결과가 없습니다.") : "종목 \(results.count)개"
                } catch { if !Task.isCancelled { state = error.localizedDescription } }
            }
    }
    private func exact() {
        let q = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let row = results.first(where: { $0.string("code").uppercased() == q }) { store.open(row); dismiss(); return }
        if q.range(of: "^[0-9]{6}$", options: .regularExpression) != nil { store.open(["market": "KR", "code": q, "name": q]); dismiss() }
        else if q.range(of: "^[A-Z][A-Z0-9.^_-]{0,23}$", options: .regularExpression) != nil { store.open(["market": "US", "code": q, "name": q]); dismiss() }
        else { state = "목록에서 종목을 선택해주세요." }
    }
}
private struct WatchlistScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 10) {
            Text("관심종목").font(.title2.bold())
            ForEach(Array(store.favorites.enumerated()), id: \.offset) { pair in
                let row = pair.element
                Button { store.open(row); dismiss() } label: { Card {
                    Text(row.string("name", row.string("code"))).font(.headline)
                    Text(row.string("market") + " · " + row.string("code")).font(.caption).foregroundStyle(Theme.sub)
                }}.buttonStyle(.plain)
            }
            Text("최근 감지 알림").font(.headline).padding(.top)
            ForEach(Array(store.alerts.enumerated()), id: \.offset) { pair in
                let row = pair.element
                Card { Text(row.string("message", row.string("title"))).font(.caption) }
            }
        }.padding(15) }.background(Theme.bg).toolbar { Button("닫기") { dismiss() } } }
            .task { await store.loadFavorites(); await store.refreshAlerts() }.preferredColorScheme(.dark)
    }
}
private struct Recent129: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if store.recent.isEmpty { Text("최근 조회한 종목이 없습니다.") }
                ForEach(Array(store.recent.enumerated()), id: \.offset) { item in
                    Button { store.open(item.element); dismiss() } label: {
                        Text([item.element["market"],item.element["code"],item.element["name"]].compactMap { $0 }.joined(separator:"  "))
                    }
                }
            }.navigationTitle("최근 종목").toolbar { Button("닫기") { dismiss() } }
        }.preferredColorScheme(.dark)
    }
}
private struct QuoteToolsScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage private var note: String
    @AppStorage private var target: String
    @AppStorage private var lower: String
    @MainActor init(store:StockStore) {
        self.store = store
        let key = store.market + "." + store.code + "."
        _note = AppStorage(wrappedValue:"",key+"note")
        _target = AppStorage(wrappedValue:"",key+"target")
        _lower = AppStorage(wrappedValue:"",key+"lower")
    }
    var body: some View {
        NavigationStack { Form {
            Section("호가 도구 · \(store.code)") {
                Text("현재가 \(store.displayPrice) · \(pct(store.change))")
                TextField("목표 가격 메모", text: $target).keyboardType(.decimalPad)
                TextField("하단 가격 메모", text: $lower).keyboardType(.decimalPad)
                TextField("메모", text: $note, axis: .vertical)
            }
            Section("화면 및 갱신") {
                Button("집중 모드 시작") { store.focus = true; dismiss() }
                Toggle("데이터 절약",isOn:$store.saver)
                Text("미국 시세 2초 · 알림 10초 간격").font(.caption)
            }
            Section("알림 이력") {
                ForEach(Array(store.alerts.prefix(20).enumerated()),id: \.offset) { pair in
                    Text(pair.element.string("message",pair.element.string("title"))).font(.caption)
                }
            }
            Section("데이터") { Text("체결강도: \(store.quote.string("exec_strength", "-"))")
                Text("시세: \(store.connection)") }
        }.scrollContentBackground(.hidden).background(Theme.bg).navigationTitle("시세 도구")
            .toolbar { Button("완료") { dismiss() } } }.preferredColorScheme(.dark)
    }
}
private struct TradeSettings: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var status = ""
    var body: some View {
        NavigationStack { Form { Section("토스 Open API · 서버 주문 접근키") {
            SecureField("32자 이상", text: $key)
            Button("저장 및 서버 상태 확인") {
                guard key.count >= 32 else { status = "접근키를 32자 이상 입력해주세요."; return }
                TradeKey.save(key); key = ""
                Task { await store.checkTrade(); status = store.tradeReady ? "서버 주문 기능 준비됨" : "서버 설정 또는 접근키를 확인해주세요." }
            }
            Button("키 삭제", role: .destructive) { TradeKey.save(""); store.tradeReady = false; store.liveTrade = false; status = "키가 삭제되었습니다." }
            Text(status).font(.caption).foregroundStyle(Theme.sub)
        }}.scrollContentBackground(.hidden).background(Theme.bg).navigationTitle("주문 API 설정")
            .toolbar { Button("닫기") { dismiss() } } }.task { await store.checkTrade() }.preferredColorScheme(.dark)
    }
}
private struct OrderScreen: View {
    @ObservedObject var store: StockStore
    let side: String
    @Environment(\.dismiss) private var dismiss
    @State private var qty = "1"
    @State private var kind = "LIMIT"
    @State private var limit = ""
    @State private var highValue = false
    @State private var reviewed = false
    @State private var result = ""
    @State private var busy = false
    @State private var orderID = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    var body: some View {
        NavigationStack { Form {
            Section(store.liveTrade ? "실계좌 주문 · 토스 Open API" : "모의투자 주문") {
                Text("\(store.name) · \(store.code) · \(store.market)")
                Text(side == "BUY" ? "매수" : "매도").foregroundStyle(side == "BUY" ? Theme.red : Theme.blue)
                TextField("수량 (주)", text: $qty).keyboardType(.numberPad)
                if store.liveTrade {
                    Picker("주문 유형", selection: $kind) { Text("지정가").tag("LIMIT"); Text("시장가").tag("MARKET") }.pickerStyle(.segmented)
                    if kind == "LIMIT" { TextField("지정가", text: $limit).keyboardType(.decimalPad) }
                    Toggle("1억원 이상 주문이면 금액을 확인했습니다", isOn: $highValue)
                }
                Text("현재가: \(store.displayPrice)").font(.caption).foregroundStyle(Theme.sub)
                if store.liveTrade { Text("실제 체결가격은 표시 가격과 다를 수 있습니다.").font(.caption).foregroundStyle(Theme.yellow) }
            }
            Section { Button(store.liveTrade ? "주문 확인" : "모의 주문 확인") { reviewed = true }
                .disabled(Int(qty) == nil || (Int(qty) ?? 0) < 1 || busy || (store.liveTrade && kind == "LIMIT" && (Double(limit) ?? 0) <= 0)) }
            if !result.isEmpty { Section { Text(result) } }
        }.scrollContentBackground(.hidden).background(Theme.bg).navigationTitle("\(side == "BUY" ? "구매" : "판매")하기")
            .toolbar { Button("닫기") { dismiss() } }
        }.confirmationDialog(store.liveTrade ? "실계좌 주문 최종 확인" : "모의 주문 확인", isPresented: $reviewed, titleVisibility: .visible) {
            Button(store.liveTrade ? "실계좌 주문 전송" : "모의 주문 전송") { Task { await submit() } }
            Button("돌아가기", role: .cancel) { }
        } message: { Text("\(store.name) (\(store.code)) · \(side) · \(qty)주\n\(store.liveTrade ? "토스증권 실계좌 주문 요청" : "가상자금 주문")") }
        .onAppear { limit = store.kr ? String(Int(store.price)) : String(format: store.price < 1 ? "%.4f" : "%.2f", store.price) }
        .preferredColorScheme(.dark)
    }
    private func submit() async {
        guard let count = Int(qty), count > 0, !busy else { return }
        busy = true; defer { busy = false }
        do {
            if store.liveTrade {
                result = try await store.liveOrder(side, qty: count, type: kind, limit: limit, highValue: highValue, id: orderID)
            } else { result = try await store.paperOrder(side, qty: count) }
        } catch { result = error.localizedDescription + "\n주문 결과가 불확실하면 새 주문을 만들지 말고 먼저 주문내역을 확인하세요." }
    }
}

private struct CryptoScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var term = ""
    @State private var matches: [[String: Any]] = []
    @State private var market = "U:KRW-BTC"
    @State private var name = "비트코인"
    @State private var quote: [String: Any] = [:]
    @State private var book: [String: Any] = [:]
    @State private var candles: [Candle] = []
    @State private var chartRange = "1D"
    @State private var tab = "quote"
    @State private var message = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(name + " · " + quote.string("code", "BTC")).font(.headline)
                    Text(quote.number("price_krw") > 0 ? money(quote.number("price_krw"), kr: true) : money(quote.number("price_native")))
                        .font(.system(size: 28, weight: .bold))
                    Text(quote.string("change_basis") + " " + pct(quote.number("change_pct")))
                        .foregroundStyle(quote.number("change_pct") >= 0 ? Theme.red : Theme.blue)
                    Text("●  " + quote.string("source", "코인 시세 연결 중")).font(.caption).foregroundStyle(Theme.green)
                    HStack {
                        TextField("코인명·심볼 검색", text: $term).textInputAutocapitalization(.characters)
                            .autocorrectionDisabled().padding(12).background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10))
                        if !term.isEmpty { Button("×") { term = "" } }
                    }
                    ForEach(Array(matches.prefix(10).enumerated()), id: \.offset) { pair in
                        let row = pair.element
                        Button { market = row.string("market"); name = row.string("name", row.string("code")); term = ""; matches = []; quote = [:]; book = [:]
                            Task { await refresh(); await loadChart() } } label: {
                            HStack { Text(row.string("name")); Spacer(); Text(row.string("code") + " · " + row.string("source"))
                                .font(.caption).foregroundStyle(Theme.sub) }.padding(12)
                        }.buttonStyle(.plain)
                    }
                    HStack { Chip(title: "호가", selected: tab == "quote") { tab = "quote" }
                        Chip(title: "차트", selected: tab == "chart") { tab = "chart"; Task { await loadChart() } } }
                    if tab == "quote" {
                        Card { VStack(spacing: 0) {
                            if !book.flag("available") { Text(book.string("reason", "호가 수신 대기")).foregroundStyle(Theme.sub).padding() }
                            ForEach(Array(book.rows("asks").prefix(9).reversed().enumerated()), id: \.offset) { pair in
                                cryptoBookRow(pair.element, ask: true)
                            }
                            cryptoBookRow(["price": quote.number("price_native")], ask: false)
                                .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 8))
                            ForEach(Array(book.rows("bids").prefix(9).enumerated()), id: \.offset) { pair in
                                cryptoBookRow(pair.element, ask: false)
                            }
                        }}
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) { HStack {
                            ForEach(["1D", "1W", "1M", "3M", "1Y"], id: \.self) { key in
                                Chip(title: key, selected: chartRange == key) { chartRange = key; Task { await loadChart() } }
                            }
                        }}
                        Card { if candles.count > 1 {
                            Chart(candles) { point in LineMark(x: .value("시점", point.id), y: .value("가격", point.close))
                                .foregroundStyle(Theme.red) }.frame(height: 300).chartXAxis(.hidden)
                        } else { Text("차트 데이터 대기").foregroundStyle(Theme.sub).frame(height: 300) } }
                    }
                    if !message.isEmpty { Text(message).font(.caption).foregroundStyle(Theme.yellow) }
                }.padding(12)
            }.background(Theme.bg).navigationTitle("코인 시세").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("닫기") { dismiss() } }
        }.preferredColorScheme(.dark)
            .task { await refresh(); await loadChart() }
            .task(id: term) {
                let q = term.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { matches = []; return }
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                do { let data = try await API.call("/api/app-crypto-v2/search?" + query(["q": q]))
                    if !Task.isCancelled { matches = data.rows("rows") } }
                catch { if !Task.isCancelled { message = error.localizedDescription } }
            }
            .task(id: market) {
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
            }
    }
    private func cryptoBookRow(_ row: [String: Any], ask: Bool) -> some View {
        let price = row.number("price")
        let rate = quote.number("krw_rate")
        let native = quote.string("unit", "KRW")
        return HStack(spacing: 4) {
            Text(ask ? row.string("size") : " ").frame(maxWidth: .infinity, alignment: .trailing).foregroundStyle(Theme.blue)
            VStack(spacing: 1) {
                Text(native == "KRW" ? money(price, kr: true) : (rate > 0 ? money(price * rate, kr: true) : money(price)))
                if native != "KRW" { Text(money(price) + " " + native).font(.system(size: 9)).foregroundStyle(Theme.sub) }
            }.frame(maxWidth: .infinity)
            Text(ask ? " " : row.string("size")).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.red)
        }.font(.system(size: 12, weight: .bold)).frame(height: 44)
    }
    private func refresh() async {
        let selected = market
        do {
            let q = try await API.call("/api/app-crypto-v2/quote?" + query(["market": selected]))
            if selected == market { quote = q; name = q.string("name", name); message = "" }
            let b = try await API.call("/api/app-crypto-v2/orderbook?" + query(["market": selected]))
            if selected == market { book = b }
        } catch { if selected == market { message = error.localizedDescription } }
    }
    private func loadChart() async {
        let selected = market, range = chartRange
        guard let data = try? await API.call("/api/app-crypto-v2/candles?" + query(["market": selected, "range": range])) else { return }
        if selected == market && range == chartRange {
            candles = data.rows("candles").enumerated().compactMap { pair in
                let value = pair.element.number("close")
                return value > 0 ? Candle(id: pair.offset, time: pair.element.string("time"), close: value,
                                          high: pair.element.number("high"), low: pair.element.number("low"),
                                          volume: pair.element.number("volume"), ma5: nil, ma20: nil) : nil
            }
        }
    }
}
