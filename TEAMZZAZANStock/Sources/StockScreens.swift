import SwiftUI

private enum StockColors {
    static let background = Color(red: 16/255, green: 18/255, blue: 23/255)
    static let header = Color(red: 20/255, green: 24/255, blue: 31/255)
    static let card = Color(red: 25/255, green: 31/255, blue: 41/255)
    static let inset = Color(red: 32/255, green: 40/255, blue: 53/255)
    static let text = Color(red: 240/255, green: 243/255, blue: 249/255)
    static let muted = Color(red: 160/255, green: 170/255, blue: 186/255)
    static let red = Color(red: 240/255, green: 68/255, blue: 93/255)
    static let blue = Color(red: 91/255, green: 141/255, blue: 239/255)
    static let green = Color(red: 46/255, green: 201/255, blue: 128/255)
    static let border = Color(red: 44/255, green: 51/255, blue: 64/255)
    static func change(_ value: Double) -> Color { value > 0.001 ? red : value < -0.001 ? blue : muted }
}

private extension View {
    func stockCard(_ padding: CGFloat = 15) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(StockColors.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(StockColors.border, lineWidth: 1))
    }
}

@main
struct TEAMZZAZANStockApp: App {
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

private enum MainTab: String, CaseIterable, Identifiable {
    case chart = "차트", quote = "호가", popular = "인기", info = "종목정보", community = "커뮤니티", investment = "내 투자"
    var id: String { rawValue }
}

private struct ScrollPositionKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct ContentView: View {
    @StateObject private var market = MarketStore()
    @AppStorage("paper_trading_enabled_ios_v1") private var paperEnabled = false
    @State private var tab: MainTab = .quote
    @State private var showSearch = false
    @State private var showFavorites = false
    @State private var compactHeader = false
    @State private var side: TradeSide?

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ScrollPositionKey.self,
                            value: geometry.frame(in: .named("stockScroll")).minY)
                    }.frame(height: 0)
                    tabContent
                        .id(tab)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 35)
                }
            }
            .coordinateSpace(name: "stockScroll")
            .onPreferenceChange(ScrollPositionKey.self) { offset in
                let next = offset < -60
                if next != compactHeader { withAnimation(.easeInOut(duration: 0.23)) { compactHeader = next } }
            }
        }
        .background(StockColors.background.ignoresSafeArea())
        .foregroundStyle(StockColors.text)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if paperEnabled && tab == .quote {
                HStack(spacing: 10) {
                    TradeButton(title: "판매하기", color: StockColors.blue) { side = .sell }
                    TradeButton(title: "구매하기", color: StockColors.red) { side = .buy }
                }
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 5)
                .background(StockColors.background)
            }
        }
        .sheet(isPresented: $showSearch) { SymbolSearchView(market: market) { tab = .quote; compactHeader = false } }
        .sheet(isPresented: $showFavorites) { FavoritesView(market: market) { tab = .quote } }
        .fullScreenCover(item: $side) { PaperOrderScreen(quoteStore: market, initialSide: $0) }
        .task(id: market.selection.key) { await market.poll() }
        .onChange(of: paperEnabled) { enabled in if !enabled && tab == .investment { tab = .quote } }
        .onChange(of: market.selection.key) { _ in compactHeader = false }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: compactHeader ? 2 : 7) {
                if !compactHeader {
                    Text("\(market.selection.market.rawValue) STOCK · MARKET MONITOR")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(StockColors.muted)
                    HStack(spacing: 7) {
                        Text(market.quote?.name ?? market.selection.code)
                            .font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text("LIVE").font(.system(size: 10, weight: .bold)).foregroundStyle(StockColors.green)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(StockColors.red.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
                    }
                } else {
                    Text(market.quote?.name ?? market.selection.code)
                        .font(.system(size: 12)).foregroundStyle(StockColors.muted).lineLimit(1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(mainPrice).font(.system(size: compactHeader ? 20 : 29, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(market.quote.map { StockFormat.percent($0.percent) } ?? "—")
                        .font(.system(size: compactHeader ? 14 : 13, weight: .bold))
                        .foregroundStyle(StockColors.change(market.quote?.percent ?? 0))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                if !compactHeader {
                    if market.selection.market == .us {
                        Text(StockFormat.usd(market.quote?.price ?? 0))
                            .font(.system(size: 12)).foregroundStyle(StockColors.muted)
                    }
                    Text("●  USD/KRW  \(market.fxRate > 0 ? String(format: "%.2f원", market.fxRate) : "연결 중") · 자동갱신")
                        .font(.system(size: 10)).foregroundStyle(StockColors.muted).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { showFavorites = true } label: { Image(systemName: "star").font(.system(size: 23)) }
                .accessibilityLabel("관심종목")
                .headerAction()
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass").font(.system(size: 22)) }
                .accessibilityLabel("종목 검색")
                .headerAction()
        }
        .padding(.horizontal, 16).padding(.vertical, compactHeader ? 9 : 15)
        .frame(maxWidth: .infinity)
        .background(StockColors.header)
    }

    private var mainPrice: String {
        guard let quote = market.quote else { return "—" }
        return quote.selection.market == .us && market.fxRate > 0
            ? StockFormat.won(quote.price * market.fxRate)
            : StockFormat.price(quote.price, market: quote.selection.market)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(MainTab.allCases.filter { $0 != .investment || paperEnabled }) { item in
                    Button { withAnimation(.easeInOut(duration: 0.2)) { tab = item } } label: {
                        Text(item.rawValue).font(.system(size: 12, weight: .bold))
                            .foregroundStyle(tab == item ? Color(red: 217/255, green: 231/255, blue: 1) : StockColors.muted)
                            .frame(minWidth: item == .community || item == .investment ? 75 : 61, minHeight: 40)
                            .background(tab == item ? StockColors.inset : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 10).padding(.bottom, 9)
        }
        .background(StockColors.header)
        .overlay(alignment: .bottom) { StockColors.border.frame(height: 1) }
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .quote: QuoteHomeView(market: market, paperEnabled: $paperEnabled)
        case .chart: ChartScreen(market: market)
        case .popular: PopularScreen(market: market) { tab = .quote }
        case .info: InfoScreen(selection: market.selection)
        case .community: CommunityScreen(selection: market.selection)
        case .investment: InvestmentsView(selection: market.selection).id(market.selection.key)
        }
    }
}

private extension View {
    func headerAction() -> some View {
        self.frame(width: 43, height: 43)
            .background(StockColors.inset, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(StockColors.border))
            .buttonStyle(.plain)
    }
}

private struct QuoteHomeView: View {
    @ObservedObject var market: MarketStore
    @Binding var paperEnabled: Bool
    @State private var fullBook = false
    @State private var showTools = false
    @State private var showNotice = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Circle().fill(StockColors.green).frame(width: 8, height: 8)
                Text(market.quote?.session ?? "실시간 연결 대기")
                    .foregroundStyle(Color(red: 184/255, green: 137/255, blue: 239/255))
                Spacer(minLength: 5)
                Text(market.selection.code).foregroundStyle(StockColors.muted)
            }.font(.system(size: 11, weight: .bold)).padding(.top, 13)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("시세 알림 설정") { showNotice = true }
                    chip("호가 도구") { showTools = true }
                    chip("호가 전체 보기 ↗") { fullBook = true }
                    chip("모의투자 \(paperEnabled ? "끄기" : "켜기")") { paperEnabled.toggle() }
                }
            }
            Button("시세 도구 · 메모 / 이력 / 절약") { showTools = true }
                .font(.system(size: 11, weight: .bold)).frame(maxWidth: .infinity, minHeight: 28)
                .background(StockColors.inset, in: RoundedRectangle(cornerRadius: 8))
            Text(market.error.map { "연결 지연 · \($0)" } ?? (market.quote == nil ? "서버 연결 중" : "서버 응답 정상 · 호가 실시간 수신"))
                .font(.system(size: 11)).foregroundStyle(StockColors.muted)
            ratioCard
            HStack {
                columnLabel("매도 잔량", "주", StockColors.blue)
                columnLabel("호가", market.selection.market == .us ? "원 · USD" : "원", StockColors.text)
                columnLabel("매수 잔량", "주", StockColors.red)
            }.padding(.top, 10)
            VStack(spacing: 0) {
                ForEach(0..<19, id: \.self) { index in
                    if index < visibleLevels.count {
                        LadderRow(level: visibleLevels[index], quote: market.quote,
                                  rate: market.fxRate, market: market.selection.market)
                    } else {
                        Color.clear.frame(height: 44)
                            .overlay(alignment: .bottom) { StockColors.border.opacity(0.22).frame(height: 0.5) }
                    }
                }
            }
            .background(StockColors.header, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(StockColors.border))
            marketStats
        }
        .sheet(isPresented: $fullBook) { FullLadderView(market: market) }
        .alert("시세 도구", isPresented: $showTools) {
            Button("닫기", role: .cancel) {}
        } message: { Text("호가 전체 보기는 별도 창에서 사용할 수 있습니다.") }
        .alert("시세 알림", isPresented: $showNotice) {
            Button("확인", role: .cancel) {}
        } message: { Text("알림 설정은 현재 iOS 버전에서 준비 중입니다.") }
    }

    private var visibleLevels: [BookLevel] {
        guard let levels = market.quote?.levels, !levels.isEmpty else { return [] }
        let nearest = levels.enumerated().min { abs($0.element.price - (market.quote?.price ?? 0)) < abs($1.element.price - (market.quote?.price ?? 0)) }?.offset ?? 0
        let start = max(0, min(max(0, levels.count - 19), nearest - 9))
        return Array(levels.dropFirst(start).prefix(19))
    }

    private var ratioCard: some View {
        let levels = market.quote?.levels ?? []
        let ask = levels.reduce(Int64(0)) { $0 + $1.ask }
        let bid = levels.reduce(Int64(0)) { $0 + $1.bid }
        let total = ask + bid
        return VStack(alignment: .leading, spacing: 6) {
            if total > 0 {
                Text(String(format: "매수 %.1f%% · 매도 %.1f%%", Double(bid) / Double(total) * 100,
                            Double(ask) / Double(total) * 100))
                Text("수신 범위: 매수 \(levels.filter { $0.bid > 0 }.count) / 매도 \(levels.filter { $0.ask > 0 }.count)단계")
                GeometryReader { g in
                    HStack(spacing: 0) {
                        StockColors.red.frame(width: g.size.width * CGFloat(bid) / CGFloat(total))
                        StockColors.blue
                    }.clipShape(Capsule())
                }.frame(height: 8)
            } else {
                Text("수신 잔량 없음 · 비율 계산 대기")
            }
            Text("호가 원천 마지막 수신: \(market.quote?.bookReceivedAt?.formatted(date: .omitted, time: .standard) ?? "대기")")
                .foregroundStyle(StockColors.muted)
        }.font(.system(size: 11)).foregroundStyle(StockColors.muted).stockCard(11)
    }

    private func columnLabel(_ title: String, _ sub: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title).foregroundStyle(color).fontWeight(.bold)
            Text(sub).foregroundStyle(StockColors.muted).font(.system(size: 9))
        }.font(.system(size: 11)).frame(maxWidth: .infinity)
    }

    private var marketStats: some View {
        let stats = market.statistics
        let currency: (String) -> String = { key in
            let n = stats[key] ?? 0
            return market.selection.market == .us
                ? (market.fxRate > 0 ? StockFormat.won(n * market.fxRate) : StockFormat.usd(n))
                : StockFormat.won(n)
        }
        return VStack(spacing: 8) {
            statRow([("52주 최고", currency("high52")), ("52주 최저", currency("low52"))])
            statRow([("시가", currency("open")), ("고가", currency("high")), ("저가", currency("low"))])
            statRow([("거래량", (stats["volume"] ?? 0) > 0 ? Int64(stats["volume"] ?? 0).formatted() : "—")])
        }.padding(.top, 5)
    }

    private func statRow(_ fields: [(String, String)]) -> some View {
        HStack(spacing: 10) {
            ForEach(fields.indices, id: \.self) { i in
                HStack(spacing: 3) {
                    Text(fields[i].0).foregroundStyle(StockColors.muted)
                    Spacer(minLength: 0)
                    Text(fields[i].1).bold().lineLimit(1).minimumScaleFactor(0.65)
                }.frame(maxWidth: .infinity)
            }
        }.font(.system(size: 10)).stockCard(12)
    }
}

private struct LadderRow: View {
    let level: BookLevel
    let quote: StockQuote?
    let rate: Double
    let market: StockMarket
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                depth(level.ask, color: StockColors.blue, width: geometry.size.width * 0.31, trailing: true)
                VStack(spacing: 1) {
                    Text(market == .us && rate > 0 ? StockFormat.won(level.price * rate) : StockFormat.price(level.price, market: market))
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(StockColors.change(percent))
                    HStack(spacing: 4) {
                        Text(StockFormat.percent(percent)).foregroundStyle(StockColors.change(percent))
                        if market == .us { Text(StockFormat.usd(level.price)).foregroundStyle(StockColors.muted) }
                    }.font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: geometry.size.width * 0.38, height: 44)
                .background(abs(level.price - (quote?.price ?? 0)) < 0.0000005 ? StockColors.inset : .clear)
                .overlay(RoundedRectangle(cornerRadius: 9)
                    .stroke(abs(level.price - (quote?.price ?? 0)) < 0.0000005 ? Color(red: 183/255, green: 208/255, blue: 1) : .clear))
                depth(level.bid, color: StockColors.red, width: geometry.size.width * 0.31, trailing: false)
            }
        }.frame(height: 44)
        .overlay(alignment: .bottom) { StockColors.border.opacity(0.28).frame(height: 0.5) }
    }
    private var percent: Double { (quote?.base ?? 0) > 0 ? (level.price / (quote?.base ?? 1) - 1) * 100 : 0 }
    private func depth(_ quantity: Int64, color: Color, width: CGFloat, trailing: Bool) -> some View {
        ZStack(alignment: trailing ? .trailing : .leading) {
            color.opacity(quantity > 0 ? 0.24 : 0).frame(width: quantity > 0 ? width * 0.76 : 0, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(quantity > 0 ? quantity.formatted() : "")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(color)
                .padding(.horizontal, 7)
        }.frame(width: width, height: 44, alignment: trailing ? .trailing : .leading)
    }
}

private struct FullLadderView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var market: MarketStore
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("닫기") { dismiss() }
                Spacer()
                Text("\(market.selection.code) · 전체 호가").bold()
                Spacer()
                Text("닫기").hidden()
            }.padding(16)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(market.quote?.levels ?? []) { level in
                        LadderRow(level: level, quote: market.quote, rate: market.fxRate, market: market.selection.market)
                    }
                    if market.quote?.levels.isEmpty != false {
                        Text("수신된 호가가 없습니다.").foregroundStyle(StockColors.muted).padding(30)
                    }
                }.background(StockColors.header)
            }
        }.foregroundStyle(StockColors.text).background(StockColors.background.ignoresSafeArea())
    }
}

private struct SearchResult: Identifiable {
    let code: String
    let name: String
    let market: StockMarket
    var id: String { "\(market.rawValue):\(code)" }
}

private struct SymbolSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var market: MarketStore
    let selected: () -> Void
    @State private var query = ""
    @State private var rows: [SearchResult] = []
    @State private var status = "이름이나 티커를 입력하세요."
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: { Image(systemName: "arrow.left").font(.title2) }
                    .accessibilityLabel("검색 닫기")
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(StockColors.muted)
                    TextField("종목명 또는 종목 코드", text: $query)
                        .focused($focused).autocorrectionDisabled().submitLabel(.search)
                        .onSubmit(openExactTicker)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(StockColors.muted) }
                            .accessibilityLabel("검색어 지우기")
                    }
                }.padding(13).background(StockColors.inset, in: RoundedRectangle(cornerRadius: 14))
            }.padding(17)
            Text(status).font(.caption).foregroundStyle(StockColors.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 23)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        Button {
                            market.choose(market: row.market, code: row.code)
                            selected(); dismiss()
                        } label: {
                            HStack(spacing: 15) {
                                Text(String(row.code.prefix(1))).font(.headline)
                                    .frame(width: 46, height: 46).background(StockColors.inset, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                                    Text("\(row.code) · \(row.market.rawValue)")
                                        .font(.caption).foregroundStyle(StockColors.muted)
                                }
                                Spacer()
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20).padding(.vertical, 10)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .foregroundStyle(StockColors.text).background(StockColors.background.ignoresSafeArea())
        .task { focused = true }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            rows = []
            guard !q.isEmpty else { status = "이름이나 티커를 입력하세요."; return }
            status = "검색 중…"
            do {
                try await Task.sleep(nanoseconds: 320_000_000)
                let data = try await StockAPI.shared.request("/api/app-symbol-search", query: [URLQueryItem(name: "q", value: q)])
                guard !Task.isCancelled else { return }
                rows = (data["rows"] as? [[String: Any]] ?? []).compactMap { item in
                    guard let type = StockMarket(rawValue: NumberText.text(item, "market")),
                          let code = item["code"] as? String else { return nil }
                    return SearchResult(code: code, name: NumberText.text(item, "name").isEmpty ? code : NumberText.text(item, "name"), market: type)
                }
                let problem = NumberText.text(data, "error")
                status = rows.isEmpty ? (problem.isEmpty ? "검색 결과가 없습니다." : problem) : "종목 \(rows.count)개"
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { status = error.localizedDescription } }
        }
    }

    private func openExactTicker() {
        let code = query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let type: StockMarket
        if code.range(of: "^[0-9]{6}$", options: .regularExpression) != nil { type = .kr }
        else if code.range(of: "^[A-Z][A-Z0-9.^_-]{0,23}$", options: .regularExpression) != nil { type = .us }
        else { status = "목록에서 종목을 선택해주세요."; return }
        market.choose(market: type, code: code); selected(); dismiss()
    }
}

private struct FavoritesView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var market: MarketStore
    let selected: () -> Void
    @State private var rows: [SearchResult] = []
    @State private var status = "관심종목을 불러오는 중…"
    var body: some View {
        NavigationView {
            List {
                if rows.isEmpty { Text(status).foregroundStyle(StockColors.muted) }
                ForEach(rows) { item in
                    Button("\(item.name) · \(item.code)") {
                        market.choose(market: item.market, code: item.code)
                        selected(); dismiss()
                    }
                }
            }.scrollContentBackground(.hidden).background(StockColors.background)
                .navigationTitle("관심종목")
                .toolbar { Button("닫기") { dismiss() } }
        }
        .task {
            do {
                let data = try await StockAPI.shared.request("/api/watchlist")
                rows = (data["items"] as? [[String: Any]] ?? []).compactMap { item in
                    guard let type = StockMarket(rawValue: NumberText.text(item, "market")),
                          let code = item["code"] as? String else { return nil }
                    return SearchResult(code: code, name: NumberText.text(item, "name").isEmpty ? code : NumberText.text(item, "name"), market: type)
                }
                status = "등록된 관심종목이 없습니다."
            } catch { status = error.localizedDescription }
        }
    }
}

private func chip(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title).font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 11).frame(height: 38)
            .background(StockColors.inset, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(StockColors.border))
    }.buttonStyle(.plain)
}

private struct ChartScreen: View {
    @ObservedObject var market: MarketStore
    @State private var range = "1D"
    @State private var candles: [Double] = []
    @State private var error = "차트를 불러오는 중…"
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("가격 차트").font(.headline); Spacer(); Text("● 실시간").font(.caption).foregroundStyle(StockColors.green) }
            HStack(alignment: .firstTextBaseline) {
                Text(market.quote.map { StockFormat.price($0.price, market: market.selection.market) } ?? "—").font(.title.bold())
                Text(market.quote.map { StockFormat.percent($0.percent) } ?? "—")
                    .foregroundStyle(StockColors.change(market.quote?.percent ?? 0))
            }
            HStack(spacing: 6) {
                ForEach(["1D", "1W", "1M", "3M", "1Y"], id: \.self) { item in
                    Button(item) { range = item }
                        .font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 35)
                        .background(range == item ? StockColors.blue.opacity(0.3) : StockColors.inset,
                                    in: RoundedRectangle(cornerRadius: 8))
                }
            }
            GeometryReader { geometry in
                if candles.count > 1 {
                    let minValue = candles.min() ?? 0
                    let spread = max(0.01, (candles.max() ?? 0) - minValue)
                    Path { path in
                        for (i, price) in candles.enumerated() {
                            let point = CGPoint(x: geometry.size.width * CGFloat(i) / CGFloat(candles.count - 1),
                                y: 15 + (geometry.size.height - 30) * (1 - CGFloat((price - minValue) / spread)))
                            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                    }.stroke(StockColors.text, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                } else {
                    Text(error).font(.subheadline).foregroundStyle(StockColors.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(height: 300).background(StockColors.header)
            Text("서버 수신 가격 데이터").font(.caption).foregroundStyle(StockColors.muted)
        }.stockCard().padding(.top, 15)
        .task(id: market.selection.key + range) {
            candles = []; error = "차트를 불러오는 중…"
            do {
                let path = market.selection.market == .us ? "/api/chart-data" : "/api/kr/chart-data"
                let data = try await StockAPI.shared.request(path, query: [URLQueryItem(name: "code", value: market.selection.code), URLQueryItem(name: "range", value: range)])
                let list = (data["candles"] ?? data["rows"] ?? data["data"]) as? [[String: Any]] ?? []
                candles = list.map { NumberText.first($0, "close", "price") }.filter { $0 > 0 }
                if candles.isEmpty {
                    let problem = NumberText.text(data, "error")
                    error = problem.isEmpty ? "차트 데이터가 없습니다." : problem
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct PopularScreen: View {
    @ObservedObject var market: MarketStore
    let selected: () -> Void
    @State private var kind = "popular"
    @State private var rows: [[String: Any]] = []
    @State private var status = "순위를 불러오는 중…"
    @State private var reload = 0
    private let kinds = [("rise", "급상승"), ("fall", "급하락"), ("popular", "인기"), ("volume", "거래량"), ("dollar", "거래대금")]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("인기").font(.title2.bold())
                Spacer()
                chip("↻ 새로고침") { reload += 1 }
            }
            Text("토스증권 공개 순위").font(.caption).foregroundStyle(StockColors.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(kinds.indices, id: \.self) { index in
                        Button(kinds[index].1) { kind = kinds[index].0 }
                            .font(.caption.bold()).padding(.horizontal, 13).frame(height: 40)
                            .background(kind == kinds[index].0 ? StockColors.blue.opacity(0.3) : StockColors.inset,
                                        in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }
            if rows.isEmpty { Text(status).font(.subheadline).foregroundStyle(StockColors.muted).stockCard() }
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                Button {
                    let code = NumberText.text(row, "symbol", "code").uppercased()
                    let type = StockMarket(rawValue: NumberText.text(row, "market")) ?? .us
                    guard !code.isEmpty else { return }
                    market.choose(market: type, code: code)
                    selected()
                } label: {
                    HStack(spacing: 12) {
                        Text("\(Int(NumberText.first(row, "rank")) > 0 ? Int(NumberText.first(row, "rank")) : i + 1)")
                            .foregroundStyle(StockColors.muted).frame(width: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(NumberText.text(row, "symbol", "code")).bold()
                            Text(NumberText.text(row, "name")).font(.caption).foregroundStyle(StockColors.muted)
                        }
                        Spacer()
                        let pct = NumberText.first(row, "pct_change")
                        Text(kind == "volume" ? "\(Int64(NumberText.first(row, "volume")).formatted())주" :
                             kind == "dollar" ? "\(Int64(NumberText.first(row, "dollar_volume")).formatted())" :
                             (row["has_pct_change"] as? Bool == true ? StockFormat.percent(pct) : "인기"))
                            .foregroundStyle(StockColors.change(pct)).font(.subheadline.bold())
                    }.stockCard(11)
                }.buttonStyle(.plain)
            }
        }.padding(.top, 16)
        .task(id: "\(kind):\(reload)") {
            rows = []; status = "순위를 불러오는 중…"
            do {
                for attempt in 0..<6 {
                    let data = try await StockAPI.shared.request("/api/market-rankings",
                        query: [URLQueryItem(name: "kind", value: kind)])
                    guard !Task.isCancelled else { return }
                    rows = data["rows"] as? [[String: Any]] ?? []
                    let problem = NumberText.text(data, "error")
                    let loading = NumberText.text(data, "status") == "loading"
                    status = rows.isEmpty ? (!problem.isEmpty ? problem : loading
                        ? "토스증권 순위를 집계 중입니다." : "현재 제공되는 순위가 없습니다.") : ""
                    if !loading || !rows.isEmpty || attempt == 5 { break }
                    try await Task.sleep(nanoseconds: 700_000_000)
                }
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { status = error.localizedDescription } }
        }
    }
}

private struct InfoScreen: View {
    let selection: SymbolSelection
    @State private var fields: [(String, String)] = []
    @State private var status = "종목정보를 불러오는 중…"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("종목정보").font(.title2.bold())
            if fields.isEmpty { Text(status).foregroundStyle(StockColors.muted).stockCard() }
            ForEach(fields.indices, id: \.self) { i in
                HStack {
                    Text(fields[i].0).foregroundStyle(StockColors.muted)
                    Spacer()
                    Text(fields[i].1).multilineTextAlignment(.trailing)
                }.font(.subheadline).stockCard(13)
            }
        }.padding(.top, 16)
        .task(id: selection.key) {
            fields = []
            do {
                let path = selection.market == .us ? "/api/stock-info" : "/api/kr/stock-info"
                let data = try await StockAPI.shared.request(path, query: [URLQueryItem(name: "code", value: selection.code)])
                let mapping = [("name", "종목명"), ("code", "종목코드"), ("market", "시장"),
                               ("sector", "섹터"), ("industry", "산업"), ("description", "기업 소개")]
                fields = mapping.compactMap { key, label in
                    let value = NumberText.text(data, key)
                    return value.isEmpty ? nil : (label, value)
                }
                if fields.isEmpty {
                    let problem = NumberText.text(data, "error")
                    status = problem.isEmpty ? "표시할 종목정보가 없습니다." : problem
                }
            } catch { status = error.localizedDescription }
        }
    }
}

private struct CommunityScreen: View {
    let selection: SymbolSelection
    @State private var sort = "popular"
    @State private var posts: [[String: Any]] = []
    @State private var status = "게시글을 불러오는 중…"
    @State private var reload = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("커뮤니티").font(.title2.bold()); Spacer(); chip("↻ 새로고침") { reload += 1 } }
            Text("TossInvest 공개 커뮤니티 · 읽기 전용").font(.caption).foregroundStyle(StockColors.muted)
            HStack {
                chip("인기순") { sort = "popular" }
                chip("최신순") { sort = "recent" }
            }
            if posts.isEmpty { Text(status).foregroundStyle(StockColors.muted).stockCard() }
            ForEach(posts.indices, id: \.self) { index in
                let post = posts[index]
                VStack(alignment: .leading, spacing: 8) {
                    Text(NumberText.text(post, "author", "nickname")).font(.caption).foregroundStyle(StockColors.muted)
                    let title = NumberText.text(post, "title")
                    if !title.isEmpty { Text(title).bold() }
                    Text(NumberText.text(post, "message", "content", "body"))
                        .font(.subheadline).lineLimit(6)
                    Text("좋아요 \(Int(NumberText.first(post, "like_count"))) · 댓글 \(Int(NumberText.first(post, "reply_count")))")
                        .font(.caption).foregroundStyle(StockColors.muted)
                }.stockCard()
            }
        }.padding(.top, 16)
        .task(id: "\(selection.key):\(sort):\(reload)") {
            posts = []; status = "게시글을 불러오는 중…"
            do {
                let data = try await StockAPI.shared.request("/api/community", query: [
                    URLQueryItem(name: "code", value: selection.code), URLQueryItem(name: "sort", value: sort)])
                posts = (data["comments"] ?? data["rows"]) as? [[String: Any]] ?? []
                if posts.isEmpty {
                    let problem = NumberText.text(data, "error")
                    status = problem.isEmpty ? "공개 게시글이 없습니다." : problem
                }
            } catch { status = error.localizedDescription }
        }
    }
}

private struct TradeButton: View {
    let title: String
    let color: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(.white)
                .background(color, in: RoundedRectangle(cornerRadius: 15))
        }.buttonStyle(.plain)
    }
}

private struct InvestmentsView: View {
    let selection: SymbolSelection
    @StateObject private var paper: PaperStore
    init(selection: SymbolSelection) {
        self.selection = selection
        _paper = StateObject(wrappedValue: PaperStore(selection: selection))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("내 투자 · \(selection.market.title)").font(.title2.bold())
                Spacer()
                Button { Task { await paper.load() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("모의계좌 새로고침")
            }
            if let account = paper.account {
                VStack(alignment: .leading, spacing: 8) {
                    Text("구매 가능 금액").font(.caption).foregroundStyle(StockColors.muted)
                    Text(StockFormat.price(account.availableCash, market: selection.market)).font(.title.bold())
                    Text("전체 모의 손익 \(signedAmount(account.totalPnl))")
                        .foregroundStyle(StockColors.change(account.totalPnl))
                }.stockCard()
                Text("보유 주식").font(.headline).padding(.top, 10)
                if account.positions.isEmpty {
                    Text("보유한 모의 주식이 없습니다.").foregroundStyle(StockColors.muted).stockCard()
                }
                ForEach(account.positions) { position in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(position.name) · \(position.code)").font(.headline)
                        Text("\(position.quantity.formatted())주 · 평균 \(StockFormat.price(position.average, market: selection.market))")
                        Text("평가손익 \(signedAmount(position.pnl)) (\(StockFormat.percent(position.pnlPercent)))")
                            .foregroundStyle(StockColors.change(position.pnl))
                    }.font(.subheadline).stockCard()
                }
                Text("예약 대기 \(account.pending.count)건").font(.headline).padding(.top, 10)
                ForEach(account.pending) { order in
                    Text("\(order.code) · \(order.side.action) \(order.quantity.formatted())주")
                        .font(.subheadline).stockCard()
                }
            } else {
                Text(paper.error ?? "모의계좌를 불러오는 중...").foregroundStyle(StockColors.muted).stockCard()
            }
            Text("설치별로 분리된 가상자금입니다. 실제 증권 계좌와 연결되지 않습니다.")
                .font(.caption).foregroundStyle(StockColors.muted)
        }.padding(.top, 16).task { await paper.load() }
    }
    private func signedAmount(_ value: Double) -> String {
        let amount = StockFormat.price(abs(value), market: selection.market)
        return (value < 0 ? "−" : "+") + (amount == "—" ? "0" : amount)
    }
}
