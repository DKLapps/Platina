import SwiftUI
import StoreKit
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore
import PlatinaStore

/// Platina Pro's screen: what is free and what Pro gives, the two plans, and one button, always on
/// the screen, for the plan picked. Opens from Settings and from Plati's free limits (`.proSheet`).
struct ProView: View {
    /// What opened the screen, for the statistics.
    let source: PaywallSource

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The product being bought, "restore" or "load".
    @State private var busy: String?
    /// The plan the person tapped; the first one, the year, until then.
    @State private var selection: String?
    /// The free trials the person can still take, by product; nil until the App Store told.
    @State private var trials: [String: Product.SubscriptionOffer]?
    @State private var message: String?
    /// The subscriber's screen is as tall as what is on it.
    @State private var memberHeight: CGFloat = 0

    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyURL = URL(string: "https://dklapps.github.io/Platina/privacy-policy.html")!

    /// The navigation bar and the room under the subscriber's screen.
    private static let memberChrome: CGFloat = 76

    var body: some View {
        NavigationStack {
            Group {
                if app.pro.isPro {
                    member
                } else {
                    offer
                }
            }
            .background(AppColors.Background.page)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Label(String(localized: "pro.close"), symbol: "xmark")
                    }
                }
            }
        }
        .presentationDetents(app.pro.isPro && memberHeight > 0 ? [.height(memberHeight + Self.memberChrome)] : [.large])
        .messageBanner($message, type: .error)
        .onAppear {
            SubscriptionReports.shared.paywallShown(from: source)
            count(.shown)
        }
        .onDisappear { count(.closed) }
        // Again when the products come: their trials are asked then.
        .task(id: app.pro.products.map(\.id)) { await prepare() }
    }

    /// Someone who has it: thanks, what is open to them and the subscription.
    private var member: some View {
        ScrollView {
            ProMemberContent()
                .screenPadding()
                .readableWidth()
                .padding(.bottom, AppSpacing.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { memberHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var offer: some View {
        ScrollView {
            VStack(spacing: AppSpacing.lg) {
                header
                ProComparison()
                Text("pro.free")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
                plansSection
                // At accessibility sizes only the button stays pinned: the rest would take
                // the screen.
                if isLargeText { smallPrint }
            }
            .screenPadding()
            .readableWidth()
            .padding(.bottom, AppSpacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { bar }
        .navigationTitle(Text("pro.name"))
    }

    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    /// The demo's prices instead of the App Store's; the check of the statistics buys for real from
    /// a test store.
    private var isDemoStore: Bool { ScreenshotDemo.isOn && !ProductAnalytics.isCheck }

    private var header: some View {
        VStack(spacing: 0) {
            PlatiCreature(mood: .happy, style: .hero, isInteractive: true)
                .frame(width: 160, height: 160)
                // The hero keeps room round itself for its bursts: the text comes closer.
                .padding(.top, -AppSpacing.lg)
                .accessibilityHidden(true)
            Text("pro.headline")
                .font(AppTypography.h2)
                .foregroundStyle(AppColors.Text.primary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Plans

    private var plans: [ProPlan] {
        if isDemoStore { return ProPlan.demo }
        let monthly = app.pro.products.first { $0.subscription?.subscriptionPeriod.unit == .month }
        return app.pro.products.map { ProPlan($0, trial: trials?[$0.id], monthlyPrice: monthly?.price) }
    }

    private var selected: ProPlan? {
        plans.first { $0.id == selection } ?? plans.first
    }

    /// The App Store gave no products and is not being asked again.
    private var isUnavailable: Bool { plans.isEmpty && app.pro.failedToLoad }

    /// The products or their trials are still on the way.
    private var isLoadingPlans: Bool { !isDemoStore && (plans.isEmpty || trials == nil) }

    @ViewBuilder
    private var plansSection: some View {
        if isUnavailable {
            StatusBanner(String(localized: "pro.unavailable"), status: .warning)
        } else if plans.isEmpty {
            StatusBannerSkeleton(lines: 2)
            StatusBannerSkeleton(lines: 2)
        } else {
            VStack(spacing: AppSpacing.sm) {
                ForEach(plans) { plan in
                    ProPlanCard(plan: plan, isSelected: plan.id == selected?.id) {
                        selection = plan.id
                    }
                    .disabled(busy != nil)
                }
            }
        }
    }

    // MARK: The bottom

    private var bar: some View {
        PinnedBar {
            mainButton
            if !isLargeText { smallPrint }
        }
    }

    @ViewBuilder
    private var mainButton: some View {
        if isUnavailable {
            DSButton(String(localized: "common.retry"), fullWidth: true, isLoading: busy == "load", isDisabled: busy != nil) {
                Task { await reload() }
            }
        } else {
            DSButton(
                selected?.buttonTitle ?? String(localized: "pro.buy"),
                fullWidth: true,
                isLoading: isLoadingPlans || (busy != nil && busy == selected?.id),
                isDisabled: busy != nil
            ) {
                guard let product = app.pro.products.first(where: { $0.id == selected?.id }) else { return }
                Task { await buy(product) }
            }
        }
    }

    /// What is charged after the trial, then restore, the terms and the privacy policy.
    private var smallPrint: some View {
        VStack(spacing: 0) {
            if let note {
                Text(verbatim: note)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    restoreLink
                    linkDot
                    termsLink
                    linkDot
                    privacyLink
                }
                VStack(spacing: 0) {
                    restoreLink
                    termsLink
                    privacyLink
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var note: String? { isLoadingPlans ? nil : selected?.note }

    private var restoreLink: some View {
        link(String(localized: "pro.restore.short"), isLoading: busy == "restore") {
            Task { await restore() }
        }
        .disabled(busy != nil)
        .accessibilityLabel(Text("pro.restore"))
    }

    private var termsLink: some View {
        link(String(localized: "pro.termsOfUse")) { openURL(Self.termsURL) }
    }

    private var privacyLink: some View {
        link(String(localized: "pro.privacy")) { openURL(Self.privacyURL) }
    }

    private var linkDot: some View {
        Text(verbatim: "·")
            .font(AppTypography.caption)
            .foregroundStyle(AppColors.Text.secondary)
            .accessibilityHidden(true)
    }

    /// A quiet line of text with a 44 pt tap area.
    private func link(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
                .opacity(isLoading ? 0 : 1)
                .overlay {
                    if isLoading { ProgressView().controlSize(.small) }
                }
                .padding(.horizontal, AppSpacing.xs)
                .frame(minWidth: AppIconSize.Tile.sm, minHeight: AppIconSize.Tile.sm)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: The App Store

    private func prepare() async {
        guard !isDemoStore else { return }
        guard !app.pro.products.isEmpty else {
            // The products that come start this task again.
            await app.pro.loadProducts()
            return
        }
        var found: [String: Product.SubscriptionOffer] = [:]
        for product in app.pro.products {
            found[product.id] = await app.pro.trial(of: product)
        }
        guard !Task.isCancelled else { return }
        if trials == nil { count(.ready) }
        trials = found
    }

    private func reload() async {
        busy = "load"
        defer { busy = nil }
        await app.pro.loadProducts()
    }

    private func count(_ step: ProductEvent.PaywallStep, _ plan: PaywallPlan? = nil) {
        ProductAnalytics.shared.capture(.paywall(step, source: source, plan: plan))
    }

    private func buy(_ product: Product) async {
        busy = product.id
        defer { busy = nil }
        let plan = PaywallPlan(productId: product.id)
        count(.purchaseStarted, plan)
        do {
            let result = try await purchase(product)
            let isPro = await app.pro.handle(result)
            switch result {
            case .success(.verified):
                count(.purchased, plan)
                ProductAnalytics.shared.capture(.proPurchased(plan, isTrial: trials?[product.id] != nil))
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
}

/// Platina Pro's screen as a sheet over the view that asks for it: Settings, the chat, a guide's
/// or a walkthrough's banner (each one can itself be in a sheet).
extension View {
    func proSheet(isPresented: Binding<Bool>, from source: PaywallSource) -> some View {
        sheet(isPresented: isPresented) { ProView(source: source) }
    }
}

/// A failed build's banner (a guide, a walkthrough's plan or a chapter): a tap retries, or opens
/// Platina Pro's screen when the free limit stopped it (code "pro"), or Settings when the person
/// has not allowed sending data to Anthropic.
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
        } else if code == WalkthroughService.noConsent {
            PlatiConsentBanner(source: source, build: retry)
        } else {
            StatusBanner(text, status: .warning, action: retry)
        }
    }
}
