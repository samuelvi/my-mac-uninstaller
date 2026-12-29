import Foundation
import Observation
import Sparkle

@MainActor @Observable final class AppUpdater: NSObject, SPUUpdaterDelegate {
    @ObservationIgnored private weak var session: Session?
    @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil
    )
    private(set) var checking = false
    let configured = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        .flatMap { Data(base64Encoded: $0) }?.count == 32

    init(session: Session) {
        self.session = session
        super.init()
    }

    var daily = UserDefaults.standard.object(forKey: "dailyAppUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(daily, forKey: "dailyAppUpdates") }
    }

    private var idle: Bool { session?.busy == false && session?.proposal == nil && session?.macProgress == nil }

    func check(background: Bool = false) {
        guard configured, idle, !checking else { return }
        if background {
            guard daily else { return }
            let last = UserDefaults.standard.object(forKey: "lastAppUpdateCheck") as? Date ?? .distantPast
            guard Date().timeIntervalSince(last) >= 86400 else { return }
        }
        do {
            let updater = controller.updater
            try updater.start()
            checking = true
            UserDefaults.standard.set(Date(), forKey: "lastAppUpdateCheck")
            if background { updater.checkForUpdatesInBackground() }
            else { updater.checkForUpdates() }
        } catch {
            if !background { session?.notice = error.localizedDescription }
        }
    }

    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        if !idle {
            session?.notice = tr("Finish the current operation and check again.",
                                 "Termina la operación actual y vuelve a buscar actualizaciones.")
        }
        return idle
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        checking = false
    }
}
