import StoreKit
import Foundation

extension RollModel {
    static let unlockID = "com.hgsldswk.oneroll.unlock"

    func refreshPurchase() async {
        guard !demo else { return }
        var unlocked = false
        for await item in StoreKit.Transaction.currentEntitlements {
            if case let .verified(receipt) = item, receipt.productID == Self.unlockID,
               receipt.revocationDate == nil, receipt.productType == .nonConsumable {
                unlocked = true
            }
        }
        pro = unlocked
        if unlocked { paywall = false }
    }

    func observePurchases() async {
        guard !demo else { return }
        for await item in StoreKit.Transaction.updates {
            if case let .verified(receipt) = item, receipt.productID == Self.unlockID {
                await refreshPurchase()
                await receipt.finish()
            }
        }
    }

    func loadPrice() async {
        guard !demo, product == nil else { return }
        product = try? await Product.products(for: [Self.unlockID]).first { $0.type == .nonConsumable }
    }

    func purchase(restore: Bool) async {
        guard !purchasing, !demo else { return }
        purchasing = true
        defer { purchasing = false }
        do {
            if restore {
                try await AppStore.sync()
                await refreshPurchase()
                message(pro ? String(localized: "已恢复高级版") : String(localized: "未找到购买记录"))
                return
            }
            guard let product else {
                await loadPrice()
                if self.product == nil { message(String(localized: "暂时无法获取价格，请稍后再试。")) }
                return
            }
            switch try await product.purchase() {
            case .success(.verified(let receipt)):
                guard receipt.productID == Self.unlockID, receipt.revocationDate == nil else {
                    await refreshPurchase()
                    return
                }
                pro = true
                paywall = false
                await receipt.finish()
            case .success(.unverified(_, _)):
                message(String(localized: "无法验证购买，请稍后恢复购买。"))
            case .pending: message(String(localized: "购买正在等待批准"))
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message(String(localized: "商店暂不可用，请稍后重试。")) }
    }
}
