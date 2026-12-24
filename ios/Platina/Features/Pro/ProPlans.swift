import SwiftUI
import StoreKit
import DesignTokens
import DesignSupport
import DesignComponents
import PlatinaCore

/// What is free and what Pro gives, as Plati's server counts it (server/assistant/wrangler.toml:
/// FREE_GAMES, FREE_MONTHLY_CALLS, MONTHLY_CALLS). Change them together.
enum ProLimits {
    static let freeGames = 1
    static let freeQuestions = 60
    static let proQuestions = 3000
}

/// A free trial's length, from the product's own introductory offer.
enum ProTrial: Equatable {
    case days(Int)
    case months(Int)

    init?(_ period: Product.SubscriptionPeriod) {
        switch period.unit {
        case .day: self = .days(period.value)
        case .week: self = .days(period.value * 7)
        case .month: self = .months(period.value)
        case .year: self = .months(period.value * 12)
        @unknown default: return nil
        }
    }
}

/// A subscription as Pro's screen shows it: the App Store's price and what follows from it.
struct ProPlan: Identifiable, Equatable {
    let id: String
    let isYearly: Bool
    /// The price as the App Store writes it.
    let price: String
    /// The yearly price a month, the monthly one a year.
    let otherPrice: String
    /// How much cheaper the year is than twelve months, in percent.
    let savings: Int?
    let trial: ProTrial?

    init(_ product: Product, trial: Product.SubscriptionOffer?, monthlyPrice: Decimal?) {
        self.init(
            id: product.id,
            isYearly: product.subscription?.subscriptionPeriod.unit == .year,
            amount: product.price,
            price: product.displayPrice,
            format: product.priceFormatStyle,
            monthlyPrice: monthlyPrice,
            trial: trial.flatMap { ProTrial($0.period) }
        )
    }

    private init(
        id: String, isYearly: Bool, amount: Decimal, price: String,
        format: Decimal.FormatStyle.Currency, monthlyPrice: Decimal?, trial: ProTrial?
    ) {
        self.id = id
        self.isYearly = isYearly
        self.price = price
        otherPrice = (isYearly ? amount / 12 : amount * 12).formatted(format)
        savings = isYearly ? monthlyPrice.flatMap { ProPricing.savingsPercent(yearly: amount, monthly: $0) } : nil
        self.trial = trial
    }

    /// The demo has no App Store: the plans as the store shows them in the USA.
    static let demo: [ProPlan] = {
        let format = Decimal.FormatStyle.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        let yearly = Decimal(3499) / 100, monthly = Decimal(499) / 100
        return [
            ProPlan(id: "yearly", isYearly: true, amount: yearly, price: yearly.formatted(format), format: format, monthlyPrice: monthly, trial: .days(7)),
            ProPlan(id: "monthly", isYearly: false, amount: monthly, price: monthly.formatted(format), format: format, monthlyPrice: monthly, trial: .days(7)),
        ]
    }()

    var title: String {
        isYearly ? String(localized: "pro.plan.year") : String(localized: "pro.plan.month")
    }

    /// "$2.92 a month, 41% less" or "$59.88 a year", the saving in the accent.
    var hint: AttributedString {
        guard isYearly else { return AttributedString(String(localized: "pro.plan.perYear \(otherPrice)")) }
        var hint = AttributedString(String(localized: "pro.plan.perMonth \(otherPrice)"))
        if let savings {
            let percent = (Double(savings) / 100).formatted(.percent.precision(.fractionLength(0)))
            var saving = AttributedString(String(localized: "pro.plan.saving \(percent)"))
            saving.foregroundColor = AppColors.Text.action
            hint += AttributedString(", ") + saving
        }
        return hint
    }

    /// The main button for this plan: the trial, when the person can still take one.
    var buttonTitle: String {
        switch trial {
        case .days(let days): String(localized: "pro.try.days \(days)")
        case .months(let months): String(localized: "pro.try.months \(months)")
        case nil: String(localized: "pro.buy")
        }
    }

    /// What is charged and when, under the button.
    var note: String {
        switch (trial != nil, isYearly) {
        case (true, true): String(localized: "pro.then.yearly \(price)")
        case (true, false): String(localized: "pro.then.monthly \(price)")
        case (false, true): String(localized: "pro.renews.yearly \(price)")
        case (false, false): String(localized: "pro.renews.monthly \(price)")
        }
    }
}

/// A plan to choose: the picked one outlined in the accent. The price goes under the title at
/// accessibility text sizes.
struct ProPlanCard: View {
    let plan: ProPlan
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button {
            HapticManager.selection()
            select()
        } label: {
            HStack(spacing: AppSpacing.md) {
                SelectionIndicator(isSelected: isSelected)
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        title
                        price
                        hint
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                        title
                        hint
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    price
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .scaledPadding(.vertical, AppSpacing.md)
            .overlay(RoundedRectangle(cornerRadius: AppRadius.xl).strokeBorder(AppColors.Border.normal))
            .selectionOutline(isSelected, cornerRadius: AppRadius.xl)
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.xl))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var title: some View {
        Text(verbatim: plan.title)
            .font(AppTypography.bodyEmphasis)
            .foregroundStyle(AppColors.Text.primary)
    }

    private var hint: some View {
        Text(plan.hint)
            .font(AppTypography.caption)
            .foregroundStyle(AppColors.Text.secondary)
            .multilineTextAlignment(.leading)
    }

    private var price: some View {
        Text(verbatim: plan.price)
            .font(AppTypography.numbers(AppTypography.bodyEmphasis))
            .foregroundStyle(AppColors.Text.primary)
    }
}

/// What the person has now against Pro: a small table, stacked at accessibility text sizes.
struct ProComparison: View {
    /// With Pro already bought, the first column is what is free, not what the person has.
    let isPro: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Line: Identifiable {
        let title: String
        let free: String
        let pro: String

        var id: String { title }
    }

    private var lines: [Line] {
        [
            Line(
                title: String(localized: "pro.table.games"),
                free: ProLimits.freeGames.formatted(),
                pro: String(localized: "pro.table.all")
            ),
            Line(
                title: String(localized: "pro.table.questions"),
                // "Up to": the server counts the model's calls, and a question can take several.
                free: String(localized: "pro.table.upTo \(ProLimits.freeQuestions.formatted())"),
                pro: String(localized: "pro.table.upTo \(ProLimits.proQuestions.formatted())")
            ),
        ]
    }

    private var freeTitle: String {
        isPro ? String(localized: "pro.table.free") : String(localized: "pro.table.now")
    }

    private var proTitle: String { String(localized: "pro.table.pro") }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stacked
            } else {
                table
            }
        }
        .cardContentPadding()
        .cardStyle()
    }

    private var table: some View {
        Grid(horizontalSpacing: AppSpacing.xl, verticalSpacing: AppSpacing.md) {
            GridRow {
                Text(verbatim: "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: freeTitle)
                    .foregroundStyle(AppColors.Text.secondary)
                Text(verbatim: proTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(AppColors.Text.primary)
            }
            .font(AppTypography.bodySmall)
            .accessibilityHidden(true)
            ForEach(lines) { line in
                Divider()
                GridRow {
                    Text(verbatim: line.title)
                        .font(AppTypography.bodySmall)
                        .foregroundStyle(AppColors.Text.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // One line for VoiceOver, with the columns' names.
                        .accessibilityLabel(Text(verbatim: spoken(line)))
                    Text(verbatim: line.free)
                        .font(AppTypography.numbers(AppTypography.bodySmall))
                        .foregroundStyle(AppColors.Text.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: line.pro)
                        .font(AppTypography.numbers(AppTypography.bodyEmphasis))
                        .foregroundStyle(AppColors.Text.action)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            ForEach(lines) { line in
                if line.id != lines.first?.id { Divider() }
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(verbatim: line.title)
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.primary)
                    Text(verbatim: "\(freeTitle): \(line.free)")
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                    Text(verbatim: "\(proTitle): \(line.pro)")
                        .font(AppTypography.bodyEmphasis)
                        .foregroundStyle(AppColors.Text.action)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spoken(_ line: Line) -> String {
        "\(line.title). \(freeTitle): \(line.free). \(proTitle): \(line.pro)"
    }
}
