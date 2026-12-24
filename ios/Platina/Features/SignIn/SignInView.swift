import SwiftUI
import DesignTokens
import DesignComponents
import PSNKit
import PlatinaCore

/// The first screen: Plati and the two ways to sign in to PSN.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var isShowingSonyLogin = false
    @State private var isShowingNPSSO = false
    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xxl) {
                PlatiCreature(mood: isSigningIn ? .thinking : .happy, style: .hero, isInteractive: true)
                    .frame(width: 220, height: 220)
                    // Still under the sign-in sheets: a sheet leaves this screen in the window,
                    // and the creature drew every frame behind Sony's page.
                    .designKitMotion(!(isShowingSonyLogin || isShowingNPSSO))
                    .accessibilityHidden(true)

                VStack(spacing: AppSpacing.sm) {
                    Text("signIn.title")
                        .font(AppTypography.h1)
                        .foregroundStyle(AppColors.Text.primary)
                    Text("signIn.subtitle")
                        .font(AppTypography.body)
                        .foregroundStyle(AppColors.Text.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: AppSpacing.md) {
                    DSButton(
                        String(localized: "signIn.psn"),
                        systemImage: "person.crop.circle.badge.checkmark",
                        fullWidth: true,
                        isLoading: isSigningIn
                    ) {
                        ProductAnalytics.shared.capture(.signInStarted(.sony))
                        isShowingSonyLogin = true
                    }
                    DSButton(
                        String(localized: "signIn.npsso"),
                        appearance: .flat,
                        fullWidth: true,
                        isDisabled: isSigningIn
                    ) {
                        ProductAnalytics.shared.capture(.signInStarted(.npsso))
                        isShowingNPSSO = true
                    }
                }

                Text("signIn.privacy")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.Text.secondary)
                    .multilineTextAlignment(.center)
            }
            .screenPadding()
            .readableWidth()
            .padding(.vertical, AppSpacing.xxxl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppColors.Background.page)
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
