import Foundation
import Observation
import Sparkle

@MainActor @Observable final class AppUpdater: NSObject, SPUUpdaterDelegate {
    @ObservationIgnored private weak var session: Session?
    @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil
    )
    @ObservationIgnored private var release: PrivateUpdate?
    private(set) var checking = false
    private(set) var message: String?
    let configured = (Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        .flatMap { Data(base64Encoded: $0) }?.count == 32

    init(session: Session) {
        self.session = session
        super.init()
    }

    var daily = UserDefaults.standard.bool(forKey: "dailyAppUpdates") {
        didSet { UserDefaults.standard.set(daily, forKey: "dailyAppUpdates") }
    }

    func setToken(_ token: String?) {
        do {
            if let token {
                try UpdateToken.save(token)
                message = tr("Token saved in Keychain.", "Token guardado en el llavero.")
            } else {
                try UpdateToken.remove()
                daily = false
                message = tr("Token removed.", "Token eliminado.")
            }
        } catch { message = error.localizedDescription }
    }

    private var idle: Bool { session?.busy == false && session?.proposal == nil && session?.macProgress == nil }

    func check(background: Bool = false) {
        guard configured, idle, !checking else { return }
        if background {
            guard daily else { return }
            let last = UserDefaults.standard.object(forKey: "lastAppUpdateCheck") as? Date ?? .distantPast
            guard Date().timeIntervalSince(last) >= 86400 else { return }
        }
        checking = true
        message = nil
        UserDefaults.standard.set(Date(), forKey: "lastAppUpdateCheck")
        Task {
            do {
                let update = try await PrivateUpdate.latest()
                guard idle, !background || daily else { checking = false; return }
                release = update
                let updater = controller.updater
                try updater.start()
                if background { updater.checkForUpdatesInBackground() }
                else { updater.checkForUpdates() }
            } catch {
                release = nil
                checking = false
                message = error.localizedDescription
                if !background { session?.notice = message }
            }
        }
    }

    func feedURLString(for updater: SPUUpdater) -> String? { release?.feed.absoluteString }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        // Never send the token to an address from the feed. Use only our fixed API endpoint.
        guard let release, request.url == release.download else { return }
        request.url = release.archive.url
        for (name, value) in release.archive.allHTTPHeaderFields ?? [:] {
            request.setValue(value, forHTTPHeaderField: name)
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
        release = nil
        checking = false
    }
}
