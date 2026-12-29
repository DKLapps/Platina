import SwiftUI
import SwiftData
import CoreSpotlight
import DesignTokens
import DesignSupport
import PlatinaStore
import PlatinaShared

@main
struct PlatinaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel

    init() {
        // Brand first, before any view renders (DesignKit README, "Using it in an app").
        DesignKitTheme.accent = PlatinaColors.accent
        // Cards and sections are a grey fill on the white page, not Liquid Glass (DesignKit
        // 8.12.0, the owner's choice: less glass). Buttons and the tab bar stay glass.
        DesignKitTheme.surface = .fill
        // Secondary text at 4.5:1 in light mode, where the system's grey is 3.4:1 (DesignKit 9.23.0).
        DesignKitTheme.secondaryText = .readable
        // Every symbol DesignKit draws, and every Image(symbol:) / Label(_:symbol:) here, is a
        // Phosphor icon from the DesignKitPhosphor product (DesignKit 8.30.0, project.yml); a name
        // with no Phosphor pair stays Apple's. Siri's App Shortcuts keep Apple symbols. The widget
        // extension sets the same in PlatinaWidgets.
        DesignKitTheme.symbols = .phosphor
        // Plati is a slime: a dome of jelly with a light in it (DesignKit 9.18.0, the owner's
        // choice of 2026-12-23). The tab's glyph takes the same shape.
        DesignKitTheme.creature = .slime
        // A Mac draws the iPad app at 77 %, and Dynamic Type does not reach the text there: every
        // text style a quarter larger on a Mac (DesignKit 9.5.0). An iPad grows by
        // .largeScreenTypeSize() in RootView.
        DesignKitTheme.macTextScale = 1.25
        DesignKitFonts.registerIfNeeded()
        // PlayStation's own trophy cups in place of a symbol (DesignKit's DesignKitSymbols.images):
        // TrophyType.systemImage names them, the asset catalog is ios/Shared/TrophyCups.xcassets.
        for cup in PlatinaPalette.cups { DesignKitSymbols.images[cup] = .main }
        // Every RemotePhoto loads through the app's cache: a picture seen before shows at once,
        // from memory or disk, and is downloaded only once (PhotoCache).
        DesignKitPhotoLoader.loader = { key, url in await PhotoCache.shared.image(key: key, url: url) }
        DesignKitPhotoLoader.cached = { key in PhotoCache.shared.cached(key) }

        // Before anything is counted; silent in our own runs, the demo below among them.
        ProductAnalytics.shared.configure()
        SubscriptionReports.shared.configure()

        // The App Store's screenshots: a made-up library in memory, nothing real touched.
        if ScreenshotDemo.isOn {
            ScreenshotDemo.installArt()
            ScreenshotDemo.setConsent()
            do {
                let container = try LibraryStore.makeContainer(inMemory: true)
                _model = State(initialValue: AppModel(container: container, client: ScreenshotDemo.client()))
            } catch {
                fatalError("SwiftData cannot create an in-memory store: \(error)")
            }
            return
        }

        #if DEBUG
        // Once, from Xcode: the whole iCloud schema into CloudKit's Development (CloudKitSchema).
        if CloudKitSchema.isRequested {
            CloudKitSchema.initialize()
        }
        #endif

        let container: ModelContainer
        do {
            container = try LibraryStore.makeContainer()
        } catch {
            // The disk refused the store: the app still works for this launch, from memory.
            do {
                container = try LibraryStore.makeContainer(inMemory: true)
            } catch {
                fatalError("SwiftData cannot create even an in-memory store: \(error)")
            }
        }
        _model = State(initialValue: AppModel(container: container))
    }

    var body: some Scene {
        // The background task's closure is Sendable: it takes the model, not the App.
        let model = model
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
                // A tap on a widget or the Live Activity.
                .onOpenURL { url in
                    if let link = WidgetLink(url) { model.open(link) }
                }
                // A game or a trophy tapped in the iPhone's search: the games tab opens it.
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    switch SpotlightIndex.target(of: activity) {
                    case .game(let gameId):
                        model.alerts.open(gameId: gameId)
                    case .trophy(let gameId, let key):
                        model.alerts.open(gameId: gameId, trophyKey: key)
                    case nil:
                        break
                    }
                }
        }
        .modelContainer(model.store.container)
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await model.backgroundRefresh()
        }
    }
}
