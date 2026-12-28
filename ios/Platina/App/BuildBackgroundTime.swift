import UIKit

/// iOS freezes an app a few seconds after the person leaves it, and Plati's build of a minute or
/// two broke off with its connection. While something is being built, the app asks for the time
/// iOS gives to finish a job (about half a minute); what does not fit goes on when the person is
/// back (`WalkthroughService`).
@MainActor
final class BuildBackgroundTime {
    private var builds = 0
    private var task = UIBackgroundTaskIdentifier.invalid

    func began() {
        builds += 1
        guard task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "plati.build") { [weak self] in
            self?.giveBack()
        }
    }

    func ended() {
        builds = max(0, builds - 1)
        if builds == 0 { giveBack() }
    }

    private func giveBack() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
