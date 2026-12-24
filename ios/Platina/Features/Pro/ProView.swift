import SwiftUI
import StoreKit
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore

/// Platina Pro's screen: what it gives, the yearly and monthly plans, restore, the terms.
/// Opens from Settings and from Plati's free limits (`.proSheet`).
struct ProView: View {
    /// What opened the screen, for the statistics.
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.openURL) private var openURL
    /// The product being bought, or "restore".
    @State private var busy: String?
    @State private var trials: [String: String] = [:]
    @State private var message: String?

    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacyURL = URL(string: "https://dklapps.github.io/Platina/privacy-policy.html")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.xl) {
                    header
                    if let message {
                        MessageBanner(message: message, type: .error)
                    }
                    FormSection {
                        UniversalRow(String(localized: "pro.feature.chat"), icon: "bubble.left.and.text.bubble.right")
                        UniversalRow(String(localized: "pro.feature.games"), icon: "map")
                        UniversalRow(String(localized: "pro.feature.photo"), icon: "checklist")
                    }
                    if app.pro.isPro {
                        StatusBanner(String(localized: "pro.active"), status: .positive, systemImage: "checkmark.seal")
                    } else {
                        plans
                    }
                    DSButton(
                        String(localized: "pro.restore"),
                        appearance: .flat,
                        fullWidth: true,
                        isLoading: busy == "restore",
                        isDisabled: busy != nil
                    ) {
                        Task { await restore() }
                    }
                    footer
                }
                .screenPadding()
                .readableWidth()
                .padding(.vertical, AppSpacing.lg)
            }
            .background(AppColors.Background.page)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "pro.close")) { dismiss() }
                }
            }
        }
        .onAppear {
            SubscriptionReports.shared.paywallShown(from: source)
            count(.shown)
        }
        .onDisappear { count(.closed) }
        .task {
            if app.pro.products.isEmpty { await app.pro.loadProducts() }
            if !app.pro.products.isEmpty { count(.ready) }
            for product in app.pro.products {
                if let offer = await app.pro.trial(of: product), let text = Self.trialText(offer.period) {
                    trials[product.id] = text
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Icon("crown.fill", size: AppIconSize.xxl, tint: .monochrome(AppColors.accent))
                .accessibilityHidden(true)
            Text("pro.title")
                .font(AppTypography.h1)
                .foregroundStyle(AppColors.Text.primary)
            Text("pro.subtitle")
                .font(AppTypography.body)
                .foregroundStyle(AppColors.Text.secondary)
        }
    }

    @ViewBuilder
    private var plans: some View {
        if ScreenshotDemo.isOn, !ProductAnalytics.isCheck {
            // The demo has no App Store: the plans as the store shows them in the USA.
            VStack(spacing: AppSpacing.md) {
                DSButton(String(localized: "pro.plan.yearly \("$34.99")"), fullWidth: true) {}
                Text(verbatim: String(localized: "pro.trial \(7)"))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                DSButton(String(localized: "pro.plan.monthly \("$4.99")"), appearance: .secondary, fullWidth: true) {}
            }
        } else if app.pro.products.isEmpty {
            if app.pro.failedToLoad {
                StatusBanner(String(localized: "pro.unavailable"), status: .warning) {
                    Task { await app.pro.loadProducts() }
                }
            } else {
                StatusBannerSkeleton()
            }
        } else {
            VStack(spacing: AppSpacing.md) {
                ForEach(app.pro.products, id: \.id) { product in
                    VStack(spacing: AppSpacing.xs) {
                        DSButton(
                            Self.planTitle(product),
                            appearance: product.id == app.pro.products.first?.id ? .primary : .secondary,
                            fullWidth: true,
                            isLoading: busy == product.id,
                            isDisabled: busy != nil
                        ) {
                            Task { await buy(product) }
                        }
                        if let trial = trials[product.id] {
                            Text(verbatim: trial)
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.Text.secondary)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("pro.terms")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
            HStack(spacing: AppSpacing.lg) {
                DSButton(String(localized: "pro.termsOfUse"), appearance: .flat, size: .small) {
                    openURL(Self.termsURL)
                }
                DSButton(String(localized: "pro.privacy"), appearance: .flat, size: .small) {
                    openURL(Self.privacyURL)
                }
            }
        }
    }

    private func count(_ step: ProductEvent.PaywallStep, _ plan: ProPlan? = nil) {
        ProductAnalytics.shared.capture(.paywall(step, source: source, plan: plan))
    }

    private func buy(_ product: Product) async {
        busy = product.id
        defer { busy = nil }
        let plan = ProPlan(productId: product.id)
        count(.purchaseStarted, plan)
        do {
            let result = try await purchase(product)
            let isPro = await app.pro.handle(result)
            switch result {
            case .success(.verified):
                count(.purchased, plan)
                ProductAnalytics.shared.capture(.proPurchased(plan, isTrial: trials[product.id] != nil))
            case .success(.unverified):
                count(.failed, plan)
            case .userCancelled:
                count(.cancelled, plan)
            case .pending:
                count(.pending, plan)
            @unknown default:
                break
            }
            if isPro { dismiss() }
        } catch {
            count(.failed, plan)
            ProductAnalytics.shared.error(.purchase, error)
            message = String(localized: "pro.error.purchase")
        }
    }

    private func restore() async {
        busy = "restore"
        defer { busy = nil }
        await app.pro.restore()
        if app.pro.isPro {
            count(.restored)
        } else {
            message = String(localized: "pro.error.restore")
        }
    }

    /// "1 year: $34.99" or "1 month: $4.99", in the App Store's price for the person.
    private static func planTitle(_ product: Product) -> String {
        if product.subscription?.subscriptionPeriod.unit == .year {
            return String(localized: "pro.plan.yearly \(product.displayPrice)")
        }
        return String(localized: "pro.plan.monthly \(product.displayPrice)")
    }

    /// "7 days free, then the price": a trial counted in days or weeks; another one says nothing.
    private static func trialText(_ period: Product.SubscriptionPeriod) -> String? {
        let days: Int
        switch period.unit {
        case .day: days = period.value
        case .week: days = period.value * 7
        default: return nil
        }
        return String(localized: "pro.trial \(days)")
    }
}

/// Platina Pro's screen as a sheet over the view that asks for it: Settings, the chat, a guide's
/// or a walkthrough's banner (each one can itself be in a sheet).
extension View {
    func proSheet(isPresented: Binding<Bool>, from source: PaywallSource) -> some View {
        sheet(isPresented: isPresented) { ProView(source: source) }
    }
}

/// A failed build's banner (a guide, a walkthrough's plan or a chapter): a tap retries, or opens
/// Platina Pro's screen when the free limit stopped it (code "pro").
struct BuildFailureBanner: View {
    let text: String
    let code: String
    /// What was being built: where Platina Pro's screen opened from.
    let source: PaywallSource
    let retry: () -> Void
    @State private var isShowingPro = false

    var body: some View {
        if code == "pro" {
            StatusBanner(String(localized: "pro.limit.games"), status: .info, systemImage: "crown") {
                isShowingPro = true
            }
            .proSheet(isPresented: $isShowingPro, from: source)
        } else {
            StatusBanner(text, status: .warning, action: retry)
        }
    }
}
