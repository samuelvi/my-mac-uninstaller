import Foundation

enum AppTrashIssue: LocalizedError, Equatable {
    case denied, cancelled

    init?(_ error: Error) {
        if error is CancellationError { self = .cancelled; return }
        var cause = error as NSError
        var denied = false
        for _ in 0..<5 {
            switch (cause.domain, cause.code) {
            case (NSCocoaErrorDomain, NSUserCancelledError), (NSOSStatusErrorDomain, -128),
                 (NSPOSIXErrorDomain, Int(ECANCELED)), (NSOSStatusErrorDomain, -60006):
                self = .cancelled
                return
            case (NSCocoaErrorDomain, NSFileWriteNoPermissionError), (NSCocoaErrorDomain, NSFileReadNoPermissionError),
                 (NSPOSIXErrorDomain, Int(EACCES)), (NSPOSIXErrorDomain, Int(EPERM)),
                 (NSOSStatusErrorDomain, -54), (NSOSStatusErrorDomain, -5000), (NSOSStatusErrorDomain, -60005):
                denied = true
            default: break
            }
            // A permission error may wrap a cancelled administrator prompt.
            guard let underlying = cause.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            cause = underlying
        }
        guard denied else { return nil }
        self = .denied
    }

    var errorDescription: String? {
        switch self {
        case .cancelled:
            tr("Uninstall cancelled. The app and its preferences were not moved.",
               "Desinstalación cancelada. La app y sus preferencias siguen en su sitio.")
        case .denied:
            tr("macOS denied the move to Trash. Check General > Permissions.",
               "macOS denegó el traslado a la Papelera. Consulta General > Permisos.")
        }
    }
}
