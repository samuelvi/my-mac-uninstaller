enum SectionID: String, CaseIterable, Identifiable {
    case apps, macUpdates, remnants, installed, discover, updates, dependencies,
         services, taps, alerts, patches, coverage, history, permissions, settings
    var id: Self { self }
    var info: (String, String) {
        switch self {
        case .apps: (tr("Installed apps", "Instaladas"), "square.grid.2x2")
        case .macUpdates: (tr("App updates", "Actualizar apps"), "arrow.down.app")
        case .remnants: (tr("Leftovers", "Residuos"), "doc.text.magnifyingglass")
        case .installed: (tr("Packages", "Paquetes"), "shippingbox")
        case .discover: (tr("Discover", "Explorar"), "magnifyingglass")
        case .updates: (tr("Homebrew updates", "Actualizar Homebrew"), "arrow.down.circle")
        case .dependencies: (tr("Dependencies", "Dependencias"), "point.3.connected.trianglepath.dotted")
        case .services: (tr("Services", "Servicios"), "gearshape.2")
        case .taps: (tr("Repositories", "Repositorios"), "externaldrive.connected.to.line.below")
        case .alerts: (tr("Advisories", "Vulnerabilidades"), "shield.lefthalf.filled")
        case .patches: (tr("Patches", "Parches"), "bandage")
        case .coverage: (tr("Coverage", "Cobertura"), "checklist")
        case .history: (tr("History", "Historial"), "clock.arrow.circlepath")
        case .permissions: (tr("Permissions", "Permisos"), "lock.shield")
        case .settings: (tr("Settings", "Ajustes"), "gear")
        }
    }
}
