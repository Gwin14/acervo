import AcervoKit
import Observation
import OSLog
import RevenueCat
import SwiftUI
import UserNotifications

/// Purchases, through RevenueCat. No other file knows where a purchase comes from.
@Observable
final class Pro {
    static let entitlement = "pro"
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    enum Period: String, Identifiable { case monthly, yearly, lifetime; var id: String { rawValue } }

    struct Plan: Identifiable {
        let period: Period
        let price: String
        /// Yearly price split by twelve, already in the store's currency.
        var perMonth: String?
        /// Days free before the first charge. Nil when the store would not give them to this person.
        var trialDays: Int?
        /// How much less a year costs than twelve months, in percent.
        var saving: Int?
        fileprivate let package: Package
        var id: Period { period }
    }

    enum Outcome { case unlocked, cancelled, pending, nothingToRestore, failed(String) }

    struct Membership: Equatable {
        var period: Period?
        var expires: Date?
        var renews: Bool
        var isTrial: Bool
    }

    private(set) var isActive: Bool
    private(set) var membership: Membership?
    private(set) var plans: [Plan] = []
    private(set) var isLoading = false
    private(set) var loadFailed = false

    @ObservationIgnored private let store = AppGroup.defaults
    @ObservationIgnored private let log = Logger(subsystem: "br.dev.fabiosantos.acervo", category: "pro")

    var access: Access { Access(isPro: isActive) }

    init() {
        // Last known answer, so the app opens right even without a connection.
        isActive = store.bool(forKey: "pro.active")
        #if DEBUG
        if let forced = Self.forced { isActive = forced }
        #endif
    }

    #if DEBUG
    /// ACERVO_PRO=1 or 0 pretends a plan, for pictures and tests.
    private static var forced: Bool? { ProcessInfo.processInfo.environment["ACERVO_PRO"].map { $0 == "1" } }
    #endif

    /// Public keys, made to live inside the app. The Test Store one must never leave development builds.
    private static var key: String {
        #if DEBUG
        "test_mFqwAPQcEZGwMVNFqTuargIiIXY"
        #else
        "appl_bLPAMfwrWyvjlgGMzHsevnEwLcZ"
        #endif
    }

    func start() {
        guard !Purchases.isConfigured else { return }
        #if DEBUG
        Purchases.logLevel = .warn
        #else
        Purchases.logLevel = .error
        #endif
        Purchases.configure(withAPIKey: Self.key)
        Task { for await info in Purchases.shared.customerInfoStream { apply(info) } }
        Task { await load() }
    }

    func load() async {
        guard Purchases.isConfigured, !isLoading else { return }
        isLoading = true
        loadFailed = false
        defer { isLoading = false }
        do {
            guard let offering = try await Purchases.shared.offerings().current else { loadFailed = true; return }
            let found: [(Period, Package)] = [(.monthly, offering.monthly), (.yearly, offering.annual), (.lifetime, offering.lifetime)].compactMap { p, k in k.map { (p, $0) } }
            let eligible = await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: found.map(\.1))
            let month = offering.monthly?.storeProduct.price
            plans = found.map { period, package in
                let product = package.storeProduct
                var plan = Plan(period: period, price: product.localizedPriceString, package: package)
                if period == .yearly {
                    plan.perMonth = product.localizedPricePerMonth
                    if let month, month > 0 {
                        let ratio = NSDecimalNumber(decimal: product.price / (month * 12)).doubleValue
                        if ratio < 0.95 { plan.saving = Int(((1 - ratio) * 100).rounded(.down)) }
                    }
                }
                if Self.canTry(eligible[package]?.status), let offer = product.introductoryDiscount, offer.paymentMode == .freeTrial { plan.trialDays = offer.subscriptionPeriod.days * offer.numberOfPeriods }
                return plan
            }
            loadFailed = plans.isEmpty
        } catch {
            log.error("Offerings: \(error.localizedDescription, privacy: .public)")
            loadFailed = plans.isEmpty
        }
    }

    /// Only a certain yes promises free days. The Test Store never knows, so development accepts "unknown".
    private static func canTry(_ s: IntroEligibilityStatus?) -> Bool {
        #if DEBUG
        s != .ineligible
        #else
        s == .eligible
        #endif
    }

    func plan(_ p: Period) -> Plan? { plans.first { $0.period == p } }

    func buy(_ plan: Plan) async -> Outcome {
        do {
            let r = try await Purchases.shared.purchase(package: plan.package)
            if r.userCancelled { return .cancelled }
            apply(r.customerInfo)
            return isActive ? .unlocked : .pending
        } catch let error as ErrorCode {
            switch error {
            case .purchaseCancelledError: return .cancelled
            case .paymentPendingError: return .pending
            case .networkError, .offlineConnectionError: return .failed(String(localized: "Sem conexão com a App Store. Tente de novo em instantes."))
            case .purchaseNotAllowedError: return .failed(String(localized: "As compras estão desligadas neste aparelho."))
            default: return .failed(String(localized: "A compra não foi concluída. Nada foi cobrado."))
            }
        } catch { return .failed(String(localized: "A compra não foi concluída. Nada foi cobrado.")) }
    }

    func restore() async -> Outcome {
        guard Purchases.isConfigured else { return .nothingToRestore }
        do {
            apply(try await Purchases.shared.restorePurchases())
            return isActive ? .unlocked : .nothingToRestore
        } catch { return .failed(String(localized: "Não deu para falar com a App Store. Tente de novo em instantes.")) }
    }

    func manage() async {
        do { try await Purchases.shared.showManageSubscriptions() } catch { AppModel.shared.openLink(URL(string: "https://apps.apple.com/account/subscriptions")!) }
    }

    private func apply(_ info: CustomerInfo) {
        let e = info.entitlements[Self.entitlement]
        var on = e?.isActive == true
        #if DEBUG
        if let forced = Self.forced { on = forced }
        #endif
        if isActive != on { withAnimation(.easeOut(duration: 0.25)) { isActive = on } }
        store.set(on, forKey: "pro.active")
        membership = e.flatMap { e in
            guard e.isActive else { return nil }
            let period: Period? = e.productIdentifier.contains("lifetime") ? .lifetime : e.productIdentifier.contains("year") ? .yearly : e.productIdentifier.contains("month") ? .monthly : nil
            var expires = e.expirationDate
            #if DEBUG
            // The Test Store runs a free week in minutes. Development sees the real length.
            if e.periodType == .trial { expires = e.latestPurchaseDate?.addingTimeInterval(7 * 86_400) }
            #endif
            return Membership(period: period, expires: expires, renews: e.willRenew, isTrial: e.periodType == .trial)
        }
        // Someone who cancelled has nothing to be warned about.
        if membership?.isTrial != true || membership?.renews != true { TrialReminder.cancel() }
    }
}

private extension SubscriptionPeriod {
    var days: Int {
        switch unit { case .day: value; case .week: value * 7; case .month: value * 30; case .year: value * 365 }
    }
}

/// One notice, two days before the first charge. Only when the person asks for it.
enum TrialReminder {
    private static let id = "pro.trial"

    static func date(before end: Date) -> Date? {
        let day = end.addingTimeInterval(-2 * 86_400)
        return day > .now ? day : nil
    }

    static func schedule(before end: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        guard let when = date(before: end) else { return false }
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Seu teste do Acervo Pro termina em 2 dias")
        c.body = String(localized: "Se quiser continuar, não precisa fazer nada. Para não ser cobrado, cancele até lá nos Ajustes.")
        c.sound = .default
        let day = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        return (try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: day, repeats: false)))) != nil
    }

    static func cancel() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id]) }
}
