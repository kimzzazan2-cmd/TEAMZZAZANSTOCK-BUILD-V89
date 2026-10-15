import SwiftUI

private enum OrderPalette {
    static let background = Color(red: 16/255, green: 18/255, blue: 23/255)
    static let card = Color(red: 25/255, green: 31/255, blue: 41/255)
    static let foreground = Color(red: 0.95, green: 0.95, blue: 0.97)
    static let muted = Color(red: 0.60, green: 0.61, blue: 0.67)
    static let border = Color(red: 44/255, green: 51/255, blue: 64/255)
    static let buy = Color(red: 240/255, green: 68/255, blue: 93/255)
    static let sell = Color(red: 91/255, green: 141/255, blue: 239/255)
    static func change(_ value: Double) -> Color { value >= 0 ? buy : sell }
}

private enum OrderMethod: Equatable { case standard, fast }
private enum FastPanel: String, CaseIterable, Hashable { case order = "주문", pending = "대기" }

private struct OrderIntent {
    let side: TradeSide
    let kind: OrderPriceKind
    let quantity: Int64
}

private struct OrderAlert: Identifiable {
    enum Content { case confirm(OrderIntent), cancel(PaperPendingOrder), message(String) }
    let id = UUID()
    let content: Content
}

struct PaperOrderScreen: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var quoteStore: MarketStore
    @StateObject private var paper: PaperStore
    let initialSide: TradeSide
    @State private var activeSide: TradeSide
    @State private var method: OrderMethod = .standard
    @State private var fastPanel: FastPanel = .order
    @State private var kind: OrderPriceKind = .current
    @State private var quantity = ""
    @State private var methodPicker = false
    @State private var alert: OrderAlert?

    init(quoteStore: MarketStore, initialSide: TradeSide) {
        self.quoteStore = quoteStore
        self.initialSide = initialSide
        _activeSide = State(initialValue: initialSide)
        _paper = StateObject(wrappedValue: PaperStore(selection: quoteStore.selection))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack {
                Spacer()
                Button("주문 방법 바꾸기") { methodPicker = true }
                    .font(.subheadline).foregroundStyle(OrderPalette.muted)
                    .underline().padding(.trailing, 12)
            }
            .frame(height: 48)
            if method == .standard { standardContent } else { fastContent }
        }
        .padding(.horizontal, 12)
        .background(OrderPalette.background.ignoresSafeArea())
        .confirmationDialog("주문 방법 바꾸기", isPresented: $methodPicker,
                            titleVisibility: .visible) {
            Button("일반 주문 · 숫자 키패드") { withAnimation(.easeInOut(duration: 0.22)) { method = .standard } }
            Button("빠른 주문 · 호가 함께 보기") { withAnimation(.easeInOut(duration: 0.22)) { method = .fast } }
        }
        .alert(item: $alert) { item in
            switch item.content {
            case .confirm(let order):
                let amount = quoteStore.quote.map { $0.price * Double(order.quantity) } ?? 0
                return Alert(title: Text("모의 주문 확인"),
                             message: Text("\(paper.selection.code) · \(order.side.action) \(order.quantity.formatted())주\n\(order.kind.rawValue) · 예상 \(money(amount))\n\n서버 주문 처리 시점의 시세로 모의 체결하거나 휴장 시 예약됩니다. 실제 계좌 주문은 발생하지 않습니다."),
                             primaryButton: .default(Text("모의 주문")) {
                                 Task { await send(order) }
                             }, secondaryButton: .cancel(Text("돌아가기")))
            case .cancel(let order):
                return Alert(title: Text("예약 주문 취소"),
                             message: Text("\(order.code) · \(order.side.action) \(order.quantity.formatted())주 예약을 취소할까요?"),
                             primaryButton: .destructive(Text("예약 취소")) {
                                 Task { await cancel(order.id) }
                             }, secondaryButton: .cancel(Text("돌아가기")))
            case .message(let message):
                return Alert(title: Text("모의투자"), message: Text(message),
                             dismissButton: .default(Text("확인")))
            }
        }
        .task {
            await paper.load()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { await paper.load() }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left").font(.title2.bold())
                    .frame(width: 45, height: 54)
            }
            .accessibilityLabel("주문 화면 닫기")
            Spacer(minLength: 0)
            VStack(spacing: 3) {
                Text(quoteStore.quote?.name ?? paper.selection.code)
                    .font(.caption).foregroundStyle(OrderPalette.muted)
                HStack(spacing: 6) {
                    Text(headerPrice)
                    Text(quoteStore.quote.map { StockFormat.percent($0.percent) } ?? "—")
                }
                .font(.headline.bold())
                .foregroundStyle(OrderPalette.change(quoteStore.quote?.percent ?? 0))
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Button { methodPicker = true } label: {
                Image(systemName: "rectangle.split.2x1")
                    .font(.title3).frame(width: 45, height: 54)
            }
            .accessibilityLabel("주문 방법 선택")
        }
        .foregroundStyle(OrderPalette.foreground)
        .frame(height: 72)
    }

    private var headerPrice: String {
        guard let quote = quoteStore.quote else { return "시세 수신 중" }
        return quote.selection.market == .us && quoteStore.fxRate > 0
            ? StockFormat.won(quote.price * quoteStore.fxRate)
            : StockFormat.price(quote.price, market: quote.selection.market)
    }

    // MARK: Standard order: price, quantity, presets, fixed number keypad

    private var standardContent: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        priceCard
                        quantityCard
                        Spacer(minLength: 20)
                        percentageShortcuts
                        numericKeypad
                    }
                    .frame(minHeight: geometry.size.height)
                    .padding(.horizontal, 4)
                }
            }
            HStack(spacing: 8) {
                Button { withAnimation(.easeInOut(duration: 0.22)) { method = .fast } } label: {
                    Label("호가", systemImage: "list.bullet.rectangle")
                        .frame(width: 91, height: 55)
                }
                .background(OrderPalette.card, in: RoundedRectangle(cornerRadius: 14))
                Button { prepareOrder(side: initialSide, kind: kind) } label: {
                    Text("\(initialSide.action) 예약하기")
                        .font(.headline.bold()).frame(maxWidth: .infinity, minHeight: 55)
                }
                .background(initialSide == .buy ? OrderPalette.buy : OrderPalette.sell,
                            in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.top, 8).padding(.bottom, 8)
            .disabled(paper.isSubmitting)
        }
    }

    private var priceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Text(initialSide == .buy ? "구매할 가격" : "판매할 가격")
                    .font(.subheadline.bold())
                Spacer(minLength: 0)
                priceChoice(.current)
                priceChoice(.market)
            }
            Text(StockFormat.price(quoteStore.quote?.price ?? 0, market: paper.selection.market))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.7)
            if paper.selection.market == .us && quoteStore.fxRate > 0,
               let price = quoteStore.quote?.price {
                Text(StockFormat.won(price * quoteStore.fxRate))
                    .font(.subheadline).foregroundStyle(OrderPalette.muted)
            }
        }
        .orderCard()
    }

    private func priceChoice(_ value: OrderPriceKind) -> some View {
        Button(value.rawValue) { kind = value }
            .font(.caption.weight(.semibold))
            .foregroundStyle(kind == value ? .white : OrderPalette.muted)
            .padding(.horizontal, 7).frame(height: 34)
            .background(kind == value ? OrderPalette.border : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8))
    }

    private var quantityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("수량  |  주").font(.subheadline.bold())
            Text(parsedQuantity > 0 ? "\(parsedQuantity.formatted())주" : "몇 주 \(initialSide.action)할까요?")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(parsedQuantity > 0 ? .white : OrderPalette.muted)
            Text(availableHint(for: initialSide))
                .font(.caption).foregroundStyle(OrderPalette.muted)
        }
        .orderCard()
    }

    private var percentageShortcuts: some View {
        HStack(spacing: 6) {
            ForEach([10, 25, 50, 100], id: \.self) { fraction in
                Button(fraction == 100 ? "최대" : "\(fraction)%") {
                    let maximum = paper.maxQuantity(for: initialSide, quote: quoteStore.quote)
                    let result = Int64(Double(maximum) * Double(fraction) / 100)
                    quantity = result > 0 ? String(result) : ""
                }
                .frame(maxWidth: .infinity, minHeight: 42)
                .overlay(Capsule().stroke(OrderPalette.border))
            }
        }
        .font(.subheadline).foregroundStyle(OrderPalette.foreground)
        .buttonStyle(.plain)
    }

    private var numericKeypad: some View {
        VStack(spacing: 1) {
            ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["00", "0", "⌫"]], id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { key in
                        Button { pressKey(key) } label: {
                            Text(key).font(.system(size: 29, weight: .light))
                                .frame(maxWidth: .infinity, minHeight: 55)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(OrderPalette.foreground)
    }

    private func pressKey(_ key: String) {
        if key == "⌫" { if !quantity.isEmpty { quantity.removeLast() }; return }
        if key == "00" && quantity.isEmpty { return }
        let digits = String((quantity + key).prefix(8))
        let value = Int64(digits) ?? 0
        quantity = value > 0 ? String(value) : ""
    }

    // MARK: Fast order: stable ladder on left, order and pending on right

    private var fastContent: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    FastLadder(quote: quoteStore.quote, market: paper.selection.market,
                               rate: quoteStore.fxRate)
                        .frame(width: geometry.size.width * 0.38)
                    Rectangle().fill(OrderPalette.border).frame(width: 1)
                    VStack(spacing: 8) {
                        Picker("주문 또는 대기", selection: $fastPanel) {
                            ForEach(FastPanel.allCases, id: \.self) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        if fastPanel == .order { fastOrderForm } else { pendingList }
                    }
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            fastFooter
        }
    }

    private var fastOrderForm: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("수량  |  주").font(.subheadline.bold())
                        Spacer(minLength: 0)
                        Button("−") { adjust(-1) }
                        Button("＋") { adjust(1) }
                    }
                    .buttonStyle(.plain)
                    TextField("주문할 수량", text: $quantity)
                        .keyboardType(.numberPad)
                        .font(.title3.bold())
                        .onChange(of: quantity) { raw in
                            let digits = String(raw.filter { $0.isNumber }.prefix(8))
                            if digits != raw { quantity = digits }
                        }
                    HStack(spacing: 4) {
                        ForEach([1, 10, 100, -1], id: \.self) { preset in
                            Button(preset == -1 ? "최대" : "\(preset)주") {
                                let result = preset < 0
                                    ? paper.maxQuantity(for: activeSide, quote: quoteStore.quote)
                                    : Int64(preset)
                                quantity = result > 0 ? String(result) : ""
                            }
                            .font(.caption).frame(maxWidth: .infinity, minHeight: 28)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(OrderPalette.muted)
                }
                .orderCard(padding: 12)
                let position = paper.account?.position(paper.selection.code)
                infoLine("내 주식 평균", position.map { StockFormat.price($0.average, market: paper.selection.market) } ?? "—")
                infoLine("현재 수익", position.map { signedMoney($0.pnl) + " (" + StockFormat.percent($0.pnlPercent) + ")" } ?? "—")
                Divider().overlay(OrderPalette.border)
                infoLine("구매 가능", paper.account.map { StockFormat.price($0.availableCash, market: paper.selection.market) } ?? "조회 중")
                infoLine("판매 가능", "\((position?.availableSell ?? 0).formatted())주")
                Divider().overlay(OrderPalette.border)
                infoLine(activeSide == .buy ? "예상 구매금액" : "예상 판매금액",
                         money((quoteStore.quote?.price ?? 0) * Double(parsedQuantity)))
                Text("최대 수량은 아래에서 선택한 매수·매도 방향에 따라 계산합니다.")
                    .font(.caption2).foregroundStyle(OrderPalette.muted)
            }
            .padding(.bottom, 16)
        }
    }

    private func infoLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(title).foregroundStyle(OrderPalette.muted)
            Spacer(minLength: 2)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 12))
        .lineLimit(2).minimumScaleFactor(0.8)
    }

    private var pendingList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let error = paper.error {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
                if paper.account?.pending.isEmpty != false {
                    Text("대기 중인 모의 주문이 없습니다.")
                        .font(.caption).foregroundStyle(OrderPalette.muted)
                        .padding(.top, 24)
                }
                ForEach(paper.account?.pending ?? []) { order in
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(order.side.action) 대기 · \(order.code)")
                            .font(.caption.bold())
                        Text("\(order.quantity.formatted())주 · \(order.message)")
                            .font(.caption2).foregroundStyle(OrderPalette.muted)
                        Button("예약 취소") {
                            alert = OrderAlert(content: .cancel(order))
                        }
                        .font(.caption).foregroundStyle(OrderPalette.sell)
                    }
                    .orderCard(padding: 10)
                }
            }
        }
    }

    private var fastFooter: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                action("현재가 판매", side: .sell, kind: .current)
                action("현재가 구매", side: .buy, kind: .current)
            }
            HStack(spacing: 8) {
                action("시장가 판매", side: .sell, kind: .market)
                action("시장가 구매", side: .buy, kind: .market)
            }
            Text(paper.account?.marketMessage ?? "모의 주문 · 최신 공개 시세 기준")
                .font(.caption2).foregroundStyle(OrderPalette.muted)
                .lineLimit(1)
        }
        .padding(.top, 8).padding(.bottom, 6)
    }

    private func action(_ label: String, side: TradeSide, kind: OrderPriceKind) -> some View {
        Button {
            activeSide = side
            prepareOrder(side: side, kind: kind)
        } label: {
            Text(label).font(.system(size: 15, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 47)
                .foregroundStyle(.white)
                .background(side == .buy ? OrderPalette.buy : OrderPalette.sell,
                            in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain).disabled(paper.isSubmitting)
    }

    private var parsedQuantity: Int64 { Int64(quantity) ?? 0 }

    private func adjust(_ delta: Int64) {
        let result = min(99_999_999, max(0, parsedQuantity + delta))
        quantity = result == 0 ? "" : String(result)
    }

    private func availableHint(for side: TradeSide) -> String {
        guard let account = paper.account else { return "모의 계좌 확인 중" }
        let maxQty = paper.maxQuantity(for: side, quote: quoteStore.quote)
        return side == .buy
            ? "구매 가능 \(StockFormat.price(account.availableCash, market: paper.selection.market)) · 최대 \(maxQty.formatted())주"
            : "판매 가능 \(maxQty.formatted())주"
    }

    private func money(_ value: Double) -> String {
        guard value > 0 else { return "—" }
        if paper.selection.market == .kr { return StockFormat.won(value) }
        return StockFormat.usd(value) + (quoteStore.fxRate > 0 ? " · \(StockFormat.won(value * quoteStore.fxRate))" : "")
    }

    private func signedMoney(_ value: Double) -> String {
        (value < 0 ? "−" : "+") +
            (StockFormat.price(abs(value), market: paper.selection.market) == "—"
             ? "0" : StockFormat.price(abs(value), market: paper.selection.market))
    }

    private func prepareOrder(side: TradeSide, kind: OrderPriceKind) {
        guard !paper.isSubmitting else { return }
        guard parsedQuantity > 0 else {
            alert = OrderAlert(content: .message("주문 수량을 입력해주세요.")); return
        }
        guard let quote = quoteStore.quote, quote.selection == paper.selection, quote.price > 0 else {
            alert = OrderAlert(content: .message("현재가를 수신한 뒤 주문해주세요.")); return
        }
        if paper.account != nil && parsedQuantity > paper.maxQuantity(for: side, quote: quote) {
            alert = OrderAlert(content: .message("모의 계좌에서 주문할 수 있는 수량을 초과했습니다.")); return
        }
        alert = OrderAlert(content: .confirm(OrderIntent(side: side, kind: kind,
                                                        quantity: parsedQuantity)))
    }

    private func send(_ order: OrderIntent) async {
        do {
            let result = try await paper.submit(order.side, quantity: order.quantity)
            let message: String
            if result.pending {
                let idLine = result.orderID.isEmpty ? "" : "\n예약 ID: \(result.orderID)"
                message = "\(order.side.action) 예약이 대기열에 저장되었습니다.\(idLine)"
            } else {
                message = "\(order.side.action) 모의 체결 처리\n\(order.quantity.formatted())주 · \(StockFormat.price(result.price, market: paper.selection.market))"
            }
            quantity = ""
            alert = OrderAlert(content: .message(message))
        } catch {
            alert = OrderAlert(content: .message(error.localizedDescription))
        }
    }

    private func cancel(_ orderID: String) async {
        do {
            try await paper.cancel(orderID)
            alert = OrderAlert(content: .message("예약 주문을 취소했습니다."))
        } catch {
            alert = OrderAlert(content: .message(error.localizedDescription))
        }
    }
}

private extension View {
    func orderCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OrderPalette.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct FastLadder: View {
    let quote: StockQuote?
    let market: StockMarket
    let rate: Double
    @State private var didScroll = false

    private var levels: [BookLevel] {
        var rows = quote?.levels ?? []
        if let current = quote?.price, current > 0,
           !rows.contains(where: { abs($0.price - current) < (market == .kr ? 0.5 : 0.000001) }) {
            rows.append(BookLevel(price: current, ask: 0, bid: 0))
        }
        return rows.sorted { $0.price > $1.price }
    }

    private var currentID: Int64? {
        guard let current = quote?.price else { return nil }
        return levels.min(by: { abs($0.price - current) < abs($1.price - current) })?.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("호가").font(.caption.bold()).foregroundStyle(OrderPalette.muted)
                .padding(.leading, 5)
            if !(quote?.levels.isEmpty == false) {
                Text("현재가만 수신\n잔량 대기")
                    .font(.caption2).foregroundStyle(OrderPalette.muted)
                    .padding(.vertical, 8)
            }
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(levels) { level in
                            ladderRow(level)
                                .id(level.id)
                        }
                    }
                }
                .onAppear { scrollInitially(with: proxy) }
                .onChange(of: levels.count) { _ in scrollInitially(with: proxy) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func scrollInitially(with proxy: ScrollViewProxy) {
        guard !didScroll, quote?.levels.isEmpty == false, let currentID else { return }
        didScroll = true
        DispatchQueue.main.async { proxy.scrollTo(currentID, anchor: .center) }
    }

    private func ladderRow(_ row: BookLevel) -> some View {
        let base = quote?.base ?? 0
        let change = base > 0 ? (row.price / base - 1) * 100 : 0
        let isCurrent = abs(row.price - (quote?.price ?? 0)) < (market == .kr ? 0.5 : 0.000001)
        let display = market == .us && rate > 0
            ? StockFormat.won(row.price * rate) : StockFormat.price(row.price, market: market)
        return VStack(alignment: .leading, spacing: 3) {
            Text(display).font(.system(size: 13, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.78)
            HStack(spacing: 3) {
                Text(StockFormat.percent(change))
                if isCurrent { Text("현재") }
            }
            .font(.caption2)
            if row.ask > 0 || row.bid > 0 {
                Text("매도 \(row.ask.formatted()) · 매수 \(row.bid.formatted())")
                    .font(.system(size: 9)).foregroundStyle(OrderPalette.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(isCurrent ? OrderPalette.foreground : OrderPalette.change(change))
        .padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(isCurrent ? Color(red: 0.18, green: 0.23, blue: 0.32) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 9))
    }
}
