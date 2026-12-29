import SwiftUI
import StoreKit
import DesignTokens
import DesignSupport
import DesignComponents

/// Platina Plus for someone who has it (docs/domains/screens.md §3.8): thanks, what is open to them,
/// until when it is paid and where to change it. Nothing is sold here.
struct ProMemberContent: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var isManaging = false

    private static let platiSize: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            hero
            FormSection(header: String(localized: "pro.member.open")) {
                UniversalRow(
                    String(localized: "pro.member.guides"),
                    icon: "map",
                    value: String(localized: "pro.member.guides.value")
                )
                UniversalRow(
                    String(localized: "pro.member.questions"),
                    icon: "bubble.left.and.bubble.right",
                    value: String(localized: "pro.member.questions.value \(ProLimits.proQuestions.formatted())")
                )
            }
            FormSection {
                if let plan = app.pro.plan {
                    UniversalRow(Self.title(plan), icon: "calendar", hint: Self.until(plan))
                }
                UniversalRow(
                    String(localized: "pro.member.manage"),
                    icon: "gearshape",
                    accessory: .action { isManaging = true }
                )
            }
            links
        }
        .manageSubscriptionsSheet(isPresented: $isManaging)
        // Again after the App Store's sheet: the person may have cancelled there.
        .task(id: isManaging) {
            guard !isManaging else { return }
            if !ScreenshotDemo.isOn {
                await app.pro.refresh()
                await app.pro.loadRenewal()
            }
        }
    }

    private var hero: some View {
        VStack(spacing: AppSpacing.xs) {
            PlatiCreature(mood: .happy, style: .hero, isInteractive: true)
                .frame(width: Self.platiSize, height: Self.platiSize)
                .accessibilityHidden(true)
            Text("pro.name")
                .font(AppTypography.h2)
                .foregroundStyle(AppColors.Text.primary)
                .accessibilityAddTraits(.isHeader)
            Text("pro.member.thanks")
                .font(AppTypography.bodySmall)
                .foregroundStyle(PlatinaColors.Card.quiet)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.xl)
        .background { PlatinaGround(light: UnitPoint(x: 0.5, y: 0.62), reach: 0.6, horizon: 0.6) }
        .platinaCardEdge()
    }

    private var links: some View {
        HStack(spacing: AppSpacing.sm) {
            link("pro.termsOfUse", ProView.termsURL)
            Text(verbatim: "·")
                .accessibilityHidden(true)
            link("pro.privacy", ProView.privacyURL)
        }
        .font(AppTypography.caption)
        .foregroundStyle(AppColors.Text.secondary)
        .frame(maxWidth: .infinity)
    }

    private func link(_ title: LocalizedStringKey, _ url: URL) -> some View {
        Button { openURL(url) } label: {
            Text(title)
                .tapTarget()
        }
        .buttonStyle(.plain)
    }

    private static func title(_ plan: ProStore.Plan) -> String {
        if plan.isTrial { return String(localized: "pro.member.plan.trial") }
        return plan.isYearly ? String(localized: "pro.member.plan.year") : String(localized: "pro.member.plan.month")
    }

    /// When it renews, or ends once cancelled; nothing until the App Store told which.
    private static func until(_ plan: ProStore.Plan) -> String? {
        guard let until = plan.until, let renews = plan.renews else { return nil }
        let day = DayText.short(until)
        guard renews else { return String(localized: "pro.member.ends \(day)") }
        return plan.isTrial ? String(localized: "pro.member.firstCharge \(day)") : String(localized: "pro.member.renews \(day)")
    }
}
