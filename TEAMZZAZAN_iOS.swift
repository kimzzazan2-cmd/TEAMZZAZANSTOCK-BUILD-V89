import SwiftUI
import Charts
import SafariServices
import Security

// TEAMZZAZAN iOS native, iOS 16+. Add this file to a new SwiftUI iOS App target.
// Android source: LauncherActivity(3).java; server: supplied app.py.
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
    static let base = URL(string: "https://teamzzazan.p-e.kr:8080")!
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
    @Published var chart: [String: Any] = [:]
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
    @Published var halt: [String: Any] = [:]
    @Published var favorites: [[String: Any]] = []
    @Published var favorite = false
    @Published var error = ""
    @Published var lastReceipt: Date?
    @Published var paper = UserDefaults.standard.bool(forKey: "ios_paper_enabled")
    @Published var tradeReady = false
    @Published var liveTrade = false
    @Published var chartRange = "1D"
    @Published var chartMA5 = true
    @Published var chartMA20 = true
    @Published var chartVolume = true
    @Published var eventLimit = 3
    @Published var alerts: [[String: Any]] = []
    @Published var ticks: [[String: Any]] = []
    private var generation = 0
    private var running = false
    private var quoteInFlight = false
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
        return age > (kr ? 8 : 4) ? "응답 지연 · \(Int(age))초 전" : "서버 응답 정상 · \(lastReceipt.formatted(date: .omitted, time: .standard))"
    }
    func open(_ item: [String: Any]) {
        let symbol = item.string("code", item.string("symbol")).uppercased()
        let nextMarket = item.string("market", "US").uppercased()
        guard !symbol.isEmpty, ["US", "KR"].contains(nextMarket) else { return }
        generation += 1
        market = nextMarket; code = symbol; name = item.string("name", symbol)
        price = 0; base = 0; quote = [:]; book = [:]; chart = [:]; ticks = []
        lastQuote = [:]; lastBook = [:]; lastTiers = []
        stockInfo = [:]; surge = [:]; events = [:]; community = [:]; halt = [:]; priceZone = [:]
        tab = "quote"; error = ""; lastReceipt = nil
        Task { await refreshSymbol(); await loadFavorites() }
    }
    func start() async {
        guard !running else { return }
        running = true
        await refreshSymbol(); await loadFavorites(); await refreshTab()
        while running {
            let snapshot = generation
            await refreshQuote(snapshot)
            if Date().timeIntervalSince(lastFx) >= 0.5 { await refreshFX() }
            if market == "US", Date().timeIntervalSince(lastHalt) > 2 { await refreshHalt() }
            if Date().timeIntervalSince(lastAlerts) > 2 { await refreshAlerts() }
            try? await Task.sleep(nanoseconds: UInt64(market == "US" ? 700_000_000 : 2_500_000_000))
        }
    }
    func stop() { running = false }
    private func accept(_ data: [String: Any], _ snapshot: Int) {
        guard snapshot == generation else { return }
        if !kr { mergeTicks(data) }
        var merged = data
        if !kr && merged.rows("order_book_tiers").isEmpty && !lastTiers.isEmpty {
            merged["order_book_tiers"] = lastTiers
        }
        if merged.object("order_book").isEmpty && !lastBook.isEmpty {
            merged["order_book"] = lastBook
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
            let stamp = first(tick, ["source_event_ms", "timestamp", "dt", "time"])
            let price = tick.number("price_usd") > 0 ? tick.number("price_usd") : tick.number("price")
            let signature = "\(stamp)|\(price)|\(quantity(tick))|\(first(tick, ["type", "trade_type_raw", "tradeType"]))"
            let identifier = first(tick, ["event_id", "eventId", "trade_id", "tradeId"])
            let key = identifier.isEmpty ? "value:\(signature)" : "id:\(identifier)"
            guard seenIDs.insert(key).inserted else { continue }
            if !stamp.isEmpty && !seenValues.insert(signature).inserted { continue }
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
        guard !quoteInFlight else { return }
        quoteInFlight = true; defer { quoteInFlight = false }
        do {
            if kr {
                let data = try await API.call("/api/kr/main-analyze?" + query(["code": code]))
                accept(data, snapshot)
            } else {
                let data = try await API.call("/api/fast-price?" + query(["code": code]))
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
            if snapshot == generation { halt = data }
        }
    }
    func refreshTab() async {
        switch tab {
        case "chart": await loadChart()
        case "popular": await loadRankings()
        case "stockinfo": await loadStockInfo(); await loadEvents()
        case "community": await loadCommunity()
        case "myinvest": await loadAccount()
        default: break
        }
    }
    func select(_ value: String) { tab = value; Task { await refreshTab() } }
    func loadChart() async {
        let snapshot = generation
        let path = kr ? "/api/kr/chart-data" : "/api/chart-data"
        do {
            let data = try await API.call(path + "?" + query(["code": code, "range": chartRange]))
            if snapshot == generation { chart = data }
        } catch { if snapshot == generation { self.error = error.localizedDescription } }
    }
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
    @State private var message = ""
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        VStack(spacing: 0) {
            if compact { compactHeader } else { header }
            Tabs(store: store)
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    GeometryReader { proxy in Color.clear.preference(key: HeaderOffset.self, value: proxy.frame(in: .named("stockScroll")).minY) }.frame(height: 1)
                    HStack { Text("●").foregroundStyle(Theme.green); Text(store.quote.string("market_status", "실시간 연결 대기"))
                        Spacer(); Text(store.code) }.font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Chip(title: "시세 알림 설정", selected: false) { watchlist = true }
                            Chip(title: store.paper ? "모의투자 끄기" : "모의투자 켜기", selected: store.paper) { store.setPaper(!store.paper) }
                            Chip(title: "주문 API 설정", selected: false) { settings = true }
                            Chip(title: "호가 도구", selected: false) { tools = true }
                            Chip(title: "최근 종목", selected: false) { watchlist = true }
                            Chip(title: "시세 복사", selected: false) { UIPasteboard.general.string = "\(store.name) (\(store.code)) · \(store.displayPrice)" }
                            Chip(title: "공유", selected: false) { share() }
                        }
                    }
                    Chip(title: "시세 도구 · 메모 / 이력 / 절약", selected: false) { tools = true }
                        .frame(maxWidth: .infinity)
                    Text(store.connection + (store.error.isEmpty ? "" : " · \(store.error)"))
                        .font(.system(size: 11)).foregroundStyle(store.error.isEmpty ? Theme.sub : Theme.yellow)
                    if !store.halt.isEmpty, ["HALTED", "QUOTE_ONLY"].contains(store.halt.string("status")) {
                        Card { VStack(alignment: .leading, spacing: 6) {
                            Text("거래정지 · \(store.halt.string("status"))").font(.headline).foregroundStyle(Theme.yellow)
                            Text(store.halt.string("reason", "공식 거래 재개 공시를 확인하세요.")).font(.caption)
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
            .sheet(isPresented: $tools) { QuoteToolsScreen(store: store) }
            .alert("안내", isPresented: Binding(get: { !message.isEmpty }, set: { if !$0 { message = "" } })) {
                Button("확인") { message = "" }
            } message: { Text(message) }
            .task { await store.start() }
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
        func add(_ price: Double, _ ask: Double, _ bid: Double, _ badge: String = "", _ indicative: Bool = false) {
            guard price.isFinite, price > 0, ask > 0 || bid > 0 || store.kr else { return }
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
        for row in rawTiers { add(value(row), row.number("ask_volume"), row.number("bid_volume"), row.string("badge"), row.flag("is_indicative")) }
        let depth = store.kr ? store.book : store.quote.object("order_book")
        for row in depth.rows("asks") { add(value(row), row.number("volume") > 0 ? row.number("volume") : row.number("size"), 0) }
        for row in depth.rows("bids") { add(value(row), 0, row.number("volume") > 0 ? row.number("volume") : row.number("size")) }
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
            HStack(spacing: 0) {
                columnTitle("매도 잔량", "주", color: Color(red: 138/255, green: 181/255, blue: 1)).frame(maxWidth: .infinity)
                columnTitle("호가", store.kr ? "원" : "원 · USD", color: Theme.text).frame(maxWidth: .infinity)
                columnTitle("매수 잔량", "주", color: Color(red: 1, green: 139/255, blue: 158/255)).frame(maxWidth: .infinity)
            }.frame(height: 40).padding(.top, 8)
            Chip(title: "호가 전체 보기  ↗", selected: false) { fullBook = true }
                .frame(maxWidth: .infinity).padding(.bottom, 6)
            limitPin(up: true).padding(.bottom, 1)
            HStack(spacing: 0) {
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
            limitPin(up: false).padding(.top, 1)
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
        let band = store.quote.object("overnight_price_band")
        let limit = up ? (band.number("verified_upper_limit") > 0 ? band.number("verified_upper_limit") : band.number("upper_limit")) :
                         (band.number("verified_lower_limit") > 0 ? band.number("verified_lower_limit") : band.number("lower_limit"))
        let color = up ? Theme.red : Theme.blue
        return HStack(spacing: 0) {
            Text(up ? "-" : " ").frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                Text(up ? "상한가" : "하한가").font(.system(size: 9, weight: .bold))
                Text(limit > 0 ? money(limit) : "-").font(.system(size: 13, weight: .bold))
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
        }.frame(height: 44)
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
    let id: Int; let time: String; let close: Double; let high: Double; let low: Double; let volume: Double
}
private struct ChartScreen: View {
    @ObservedObject var store: StockStore
    private var candles: [Candle] {
        store.chart.rows("candles").enumerated().compactMap { pair in
            let index = pair.offset, row = pair.element
            let close = row.number("close") > 0 ? row.number("close") : row.number("c")
            return close > 0 ? Candle(id: index, time: row.string("time", row.string("date", String(index))),
                                      close: close, high: row.number("high"), low: row.number("low"), volume: row.number("volume")) : nil
        }
    }
    var body: some View {
        Card { VStack(alignment: .leading, spacing: 10) {
            Text("가격 차트").font(.headline)
            HStack { Text(store.displayPrice).font(.title2.bold()); Text(pct(store.change)).foregroundStyle(store.change >= 0 ? Theme.red : Theme.blue) }
            Text(store.chart.string("source") + " · " + store.chart.string("interval_label")).font(.caption2).foregroundStyle(Theme.sub)
            ScrollView(.horizontal, showsIndicators: false) { HStack {
                ForEach([("1D", "1일"), ("1W", "1주"), ("1M", "1개월"), ("3M", "3개월"), ("1Y", "1년")], id: \.0) { pair in
                    Chip(title: pair.1, selected: store.chartRange == pair.0) { store.chartRange = pair.0; Task { await store.loadChart() } }
                }
            }}
            HStack {
                Chip(title: "MA5", selected: store.chartMA5) { store.chartMA5.toggle() }
                Chip(title: "MA20", selected: store.chartMA20) { store.chartMA20.toggle() }
                Chip(title: "거래량", selected: store.chartVolume) { store.chartVolume.toggle() }
            }
            if candles.count > 1 {
                Chart {
                    ForEach(candles) { point in LineMark(x: .value("시점", point.id), y: .value("가격", point.close))
                        .foregroundStyle(Theme.red) }
                    if store.chartMA5 { ForEach(average(5)) { point in LineMark(x: .value("시점", point.id), y: .value("MA5", point.close)).foregroundStyle(Theme.yellow) } }
                    if store.chartMA20 { ForEach(average(20)) { point in LineMark(x: .value("시점", point.id), y: .value("MA20", point.close)).foregroundStyle(Theme.blue) } }
                }.frame(height: 260).chartXAxis(.hidden)
                if store.chartVolume { Chart(candles) { point in BarMark(x: .value("시점", point.id), y: .value("거래량", point.volume)).foregroundStyle(Theme.blue) }.frame(height: 65).chartXAxis(.hidden) }
            } else { ProgressView("차트 데이터 대기").frame(maxWidth: .infinity).frame(height: 240) }
            HStack { Text("기간 고가 \(money(store.chart.number("high"), kr: store.kr))")
                Spacer(); Text("기간 저가 \(money(store.chart.number("low"), kr: store.kr))") }.font(.caption).foregroundStyle(Theme.sub)
        }}
    }
    private func average(_ length: Int) -> [Candle] {
        let data = candles
        guard data.count >= length else { return [] }
        return (length - 1..<data.count).map { end in
            let value = data[end - length + 1...end].map(\.close).reduce(0, +) / Double(length)
            return Candle(id: data[end].id, time: data[end].time, close: value, high: 0, low: 0, volume: 0)
        }
    }
}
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
private struct QuoteToolsScreen: View {
    @ObservedObject var store: StockStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quote_note") private var note = ""
    @AppStorage("quote_target") private var target = ""
    @AppStorage("quote_stop") private var lower = ""
    var body: some View {
        NavigationStack { Form {
            Section("호가 도구 · \(store.code)") {
                Text("현재가 \(store.displayPrice) · \(pct(store.change))")
                TextField("목표 가격 메모", text: $target).keyboardType(.decimalPad)
                TextField("하단 가격 메모", text: $lower).keyboardType(.decimalPad)
                TextField("메모", text: $note, axis: .vertical)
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
                                          volume: pair.element.number("volume")) : nil
            }
        }
    }
}
