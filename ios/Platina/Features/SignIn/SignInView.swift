import SwiftUI
import DesignTokens
import DesignComponents
import PSNKit
import PlatinaCore

/// The first screen: what the app shows once signed in (two made-up games), Plati, and the two ways
/// to sign in to PSN. The sign-in button is on the screen whatever the text size.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isShowingSonyLogin = false
    @State private var isShowingNPSSO = false
    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                SignInExample()

                PlatiCreature(mood: isSigningIn ? .thinking : .happy, style: .hero, isInteractive: true)
                    .frame(width: 180, height: 180)
                    // Still under the sign-in sheets: a sheet leaves this screen in the window,
                    // and the creature drew every frame behind Sony's page.
                    .designKitMotion(!(isShowingSonyLogin || isShowingNPSSO))
                    .accessibilityHidden(true)

                VStack(spacing: AppSpacing.sm) {
                    Text("signIn.title")
                        .font(AppTypography.h1)
                        .foregroundStyle(AppColors.Text.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text("signIn.subtitle")
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                // At accessibility sizes only the button stays pinned.
                if isLargeText { otherWays }
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.lg)
        }
        // On a tall screen the content stands in the middle, not under the clock.
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .background(AppColors.Background.page)
        // The screenshots' UI test relaunches an app that opened here instead of its demo.
        .accessibilityIdentifier("signIn")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PinnedBar(showsDivider: false) {
                DSButton(String(localized: "signIn.psn"), fullWidth: true, isLoading: isSigningIn) {
                    ProductAnalytics.shared.capture(.signInStarted(.sony))
                    isShowingSonyLogin = true
                }
                if !isLargeText { otherWays }
            }
        }
        .overlay(alignment: .top) {
            if let message = errorMessage ?? model.signOutReason {
                MessageBanner(message: message, type: .error)
                    .screenPadding()
                    .readableWidth()
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture {
                        errorMessage = nil
                        model.signOutReason = nil
                    }
            }
        }
        .animation(AppAnimation.gentleSpring, value: errorMessage)
        .sheet(isPresented: $isShowingSonyLogin) {
            SonyLoginSheet { result in
                isShowingSonyLogin = false
                Task { await signIn(with: result) }
            }
        }
        .sheet(isPresented: $isShowingNPSSO) {
            NPSSOSheet { token in
                try await model.signIn(npsso: token, method: .npsso)
            }
        }
    }

    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    /// Where the password goes, and the sign-in with a token.
    private var otherWays: some View {
        VStack(spacing: 0) {
            Text("signIn.privacy")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
                .multilineTextAlignment(.center)
            Button {
                ProductAnalytics.shared.capture(.signInStarted(.npsso))
                isShowingNPSSO = true
            } label: {
                Text("signIn.npsso")
                    .font(AppTypography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(AppColors.Text.action)
                    .padding(.horizontal, AppSpacing.md)
                    .frame(minHeight: AppIconSize.Tile.sm)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSigningIn)
        }
        .frame(maxWidth: .infinity)
    }

    private func signIn(with result: SonyLoginResult) async {
        errorMessage = nil
        guard case .npsso(let token) = result else {
            ProductAnalytics.shared.error(.signIn, reason: "no_token")
            errorMessage = String(localized: "error.signInFailed")
            return
        }
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            try await model.signIn(npsso: token)
        } catch {
            errorMessage = error.userMessage
        }
    }
}

/// What the app tells about the person's games, on two invented ones: marked as an example, so
/// nobody takes them for their own.
private struct SignInExample: View {
    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Text("signIn.example")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.Text.secondary)
            ExampleGameCard(
                art: "emberfall",
                title: String(localized: "path.left.platinum \(4)"),
                progress: 0.79,
                next: String(localized: "signIn.example.trophy.gate")
            )
            ExampleGameCard(
                art: "neonrally",
                title: String(localized: "path.left.platinum \(13)"),
                progress: 0.64,
                next: String(localized: "signIn.example.trophy.echo")
            )
        }
        // A phone's narrow column on an iPad too.
        .readableWidth(AppLayout.cardMinWidth)
        .accessibilityElement(children: .combine)
    }
}

private struct ExampleGameCard: View {
    /// The demo's game whose icon it draws (`DemoArt`).
    let art: String
    let title: String
    let progress: Double
    let next: String
    @State private var picture: UIImage?

    var body: some View {
        ThumbnailRow(title: title) {
            ZStack {
                Rectangle()
                    .fill(AppColors.Background.containerStrong)
                if let picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .accessibilityHidden(true)
        } details: {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                LinearProgressBar(value: progress, height: 6)
                    .accessibilityHidden(true)
                Text("signIn.example.next \(next)")
            }
        }
        .padding(AppSpacing.md)
        .cardStyle()
        .animation(AppAnimation.gentleSpring, value: picture != nil)
        .task {
            guard picture == nil, let url = URL(string: "demo://art/\(art)/icon") else { return }
            // Drawn on the device, away from the main thread: the sign-in shows at once.
            picture = await Task.detached(priority: .userInitiated) { DemoArt.image(for: url) }.value
        }
    }
}
