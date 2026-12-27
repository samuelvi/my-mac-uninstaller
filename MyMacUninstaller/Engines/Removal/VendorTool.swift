import Foundation

enum VendorTool: Equatable, Sendable {
    case uninstaller(URL)
    case docktopus
    case manual

    func target(_ app: InstalledApp) -> URL {
        switch self {
        case .uninstaller(let url): url
        case .docktopus, .manual: app.url
        }
    }

    var instructions: String {
        switch self {
        case .docktopus:
            tr("In Docktopus, choose Settings > Uninstall. Export anything you need first: it permanently deletes local data.",
               "En Docktopus, abre Settings > Uninstall. Exporta antes lo que necesites: borra definitivamente los datos locales.")
        case .uninstaller:
            tr("Follow the vendor’s instructions. Return here afterwards to review leftovers.",
               "Sigue las instrucciones del fabricante. Al terminar, vuelve para revisar los residuos.")
        case .manual:
            tr("No separate uninstaller was verified. Check Settings or Help in the app, then return to review leftovers.",
               "No se verificó un desinstalador independiente. Busca la opción en Ajustes o Ayuda de la app y vuelve para revisar residuos.")
        }
    }

    static func matches(_ name: String, appName: String, sharedFolder: Bool) -> Bool {
        let value = name.lowercased()
        guard value.hasSuffix(".app"), value.contains("uninstall") || value.contains("desinstal") else { return false }
        guard sharedFolder else { return true }
        let product = String(value.dropLast(4))
            .replacingOccurrences(of: "uninstaller", with: "")
            .replacingOccurrences(of: "uninstall", with: "")
            .replacingOccurrences(of: "desinstalador de", with: "")
            .replacingOccurrences(of: "desinstalador", with: "")
            .replacingOccurrences(of: "desinstalar", with: "")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-_")))
        return product == appName.lowercased()
    }
}

enum EmbeddedComponents {
    // Ordinary plug-ins live and disappear with their host; unknown layouts need review.
    static func selfContained(_ urls: [URL]) -> Bool {
        urls.allSatisfy {
            ["bundle", "appex", "plugin", "qlgenerator", "mdimporter"].contains($0.pathExtension.lowercased()) &&
                (try? Stamp.read($0).directory) == true
        }
    }
}
