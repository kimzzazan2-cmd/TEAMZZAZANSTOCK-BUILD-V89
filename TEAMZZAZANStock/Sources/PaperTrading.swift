import Foundation
import SwiftUI

enum TradeSide: String, Hashable, Identifiable {
    case buy = "BUY"
    case sell = "SELL"

    var id: String { rawValue }
    var action: String { self == .buy ? "구매" : "판매" }
}

enum OrderPriceKind: String, Hashable {
    case current = "현재가"
    case market = "시장가"
}

struct PaperPosition: Identifiable {
    let code: String
    let name: String
    let quantity: Int64
    let reservedSell: Int64
    let average: Double
    let last: Double
    let pnl: Double
    let pnlPercent: Double
    var id: String { code }
    var availableSell: Int64 { max(0, quantity - reservedSell) }
}

struct PaperPendingOrder: Identifiable {
    let id: String
    let code: String
    let side: TradeSide
    let quantity: Int64
    let status: String
    let message: String
}

struct PaperAccount {
    let market: StockMarket
    let cash: Double
    let availableCash: Double
    let totalPnl: Double
    let positions: [PaperPosition]
    let pending: [PaperPendingOrder]
    let marketMessage: String

    func position(_ code: String) -> PaperPosition? {
        positions.first { $0.code.caseInsensitiveCompare(code) == .orderedSame }
    }

    static func parse(_ json: [String: Any], market: StockMarket) -> PaperAccount {
        let kr = market == .kr
        let positions: [PaperPosition] = (json["positions"] as? [[String: Any]] ?? []).compactMap { row in
            let code = NumberText.text(row, kr ? "code" : "ticker")
            guard !code.isEmpty else { return nil }
            return PaperPosition(code: code, name: NumberText.text(row, "name").isEmpty ? code : NumberText.text(row, "name"),
                                 quantity: Int64(max(0, NumberText.first(row, "qty"))),
                                 reservedSell: Int64(max(0, NumberText.first(row, "reserved_sell_qty"))),
                                 average: NumberText.first(row, kr ? "avg_price_krw" : "avg_price_usd"),
                                 last: NumberText.first(row, kr ? "last_price_krw" : "last_price_usd"),
                                 pnl: NumberText.first(row, kr ? "unrealized_pnl_krw" : "unrealized_pnl_usd"),
                                 pnlPercent: NumberText.first(row, "unrealized_pnl_pct"))
        }
        let pending: [PaperPendingOrder] = (json["pending_orders"] as? [[String: Any]] ?? []).compactMap { row in
            let id = NumberText.text(row, "id")
            let status = NumberText.text(row, "status").uppercased()
            guard !id.isEmpty && (status == "PENDING" || status == "PROCESSING") else { return nil }
            return PaperPendingOrder(id: id, code: NumberText.text(row, kr ? "code" : "ticker"),
                                     side: NumberText.text(row, "side").uppercased() == "SELL" ? .sell : .buy,
                                     quantity: Int64(max(0, NumberText.first(row, "qty"))),
                                     status: status, message: NumberText.text(row, "message"))
        }
        let gate = json[kr ? "market_gate" : "market"] as? [String: Any] ?? [:]
        let message = NumberText.text(gate, "message")
        return PaperAccount(market: market,
                            cash: NumberText.first(json, kr ? "cash_krw" : "cash_usd"),
                            availableCash: NumberText.first(json, kr ? "available_cash_krw" : "available_cash_usd"),
                            totalPnl: NumberText.first(json, kr ? "total_pnl_krw" : "total_pnl_usd"),
                            positions: positions, pending: pending,
                            marketMessage: message.isEmpty ? "모의 주문 · 서버 시세 기준" : message)
    }
}

struct PaperReceipt {
    let pending: Bool
    let orderID: String
    let price: Double
}

@MainActor
final class PaperStore: ObservableObject {
    let selection: SymbolSelection
    @Published private(set) var account: PaperAccount?
    @Published private(set) var isLoading = false
    @Published private(set) var isSubmitting = false
    @Published private(set) var error: String?

    init(selection: SymbolSelection) { self.selection = selection }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let path = selection.market == .kr ? "/api/paper/kr/account" : "/api/paper/account"
            let json = try await StockAPI.shared.request(path,
                        query: [URLQueryItem(name: "code", value: selection.code)], paper: true)
            guard !Task.isCancelled else { return }
            account = PaperAccount.parse(json, market: selection.market)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func maxQuantity(for side: TradeSide, quote: StockQuote?) -> Int64 {
        guard let account else { return 0 }
        if side == .sell { return account.position(selection.code)?.availableSell ?? 0 }
        guard let price = quote?.price, price > 0 else { return 0 }
        return Int64(max(0, floor(account.availableCash / price)))
    }

    func submit(_ side: TradeSide, quantity: Int64) async throws -> PaperReceipt {
        guard !isSubmitting else { throw StockServiceError.server("이전 주문을 처리 중입니다.") }
        guard quantity > 0 else { throw StockServiceError.server("수량을 입력해주세요.") }
        isSubmitting = true
        defer { isSubmitting = false }
        let kr = selection.market == .kr
        let path = kr ? "/api/paper/kr/order" : "/api/paper/order"
        var body: [String: Any] = ["side": side.rawValue, "qty": quantity]
        body[kr ? "code" : "ticker"] = selection.code
        let json = try await StockAPI.shared.request(path, method: "POST", body: body, paper: true)
        guard json["ok"] as? Bool == true else {
            throw StockServiceError.server("모의 주문을 확인하지 못했습니다.")
        }
        if let updated = json["account"] as? [String: Any] {
            account = PaperAccount.parse(updated, market: selection.market)
        } else { await load() }
        let pending = json["pending"] as? Bool ?? false
        let row = json[pending ? "order" : "trade"] as? [String: Any] ?? [:]
        return PaperReceipt(pending: pending, orderID: NumberText.text(row, "id"),
                            price: NumberText.first(row, kr ? "price_krw" : "price_usd"))
    }

    func cancel(_ orderID: String) async throws {
        guard !orderID.isEmpty else { return }
        let kr = selection.market == .kr
        let path = kr ? "/api/paper/kr/pending/cancel" : "/api/paper/pending/cancel"
        var body: [String: Any] = ["order_id": orderID]
        body[kr ? "code" : "ticker"] = selection.code
        let json = try await StockAPI.shared.request(path, method: "POST", body: body, paper: true)
        if let updated = json["account"] as? [String: Any] {
            account = PaperAccount.parse(updated, market: selection.market)
        } else { await load() }
    }
}
