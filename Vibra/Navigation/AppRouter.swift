import Domain
import Foundation
import HomeFeature
import LibraryFeature
import Observation

nonisolated enum AppPhase {
    case splash
    case auth
    case main
}

nonisolated enum AppTab: CaseIterable, Hashable {
    case home
    case search
    case library
    case account

    var title: String {
        switch self {
        case .home: String(localized: "Inicio")
        case .search: String(localized: "Buscar")
        case .library: String(localized: "Biblioteca")
        case .account: String(localized: "Cuenta")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .search: "magnifyingglass"
        case .library: "books.vertical.fill"
        case .account: "person.crop.circle.fill"
        }
    }
}

/// Páginas que se apilan dentro de una pestaña.
nonisolated enum Route: Hashable {
    case album(id: String)
    case artist(id: String)
    case playlist(id: String)
    case librarySection(LibraryViewModel.Section)
    case shelf(HomeShelf)
}

/// Hojas que se presentan sobre las pestañas.
nonisolated enum SheetDestination: Identifiable {
    /// Canción bloqueada (la respuesta `403`).
    case lockedTrack(Track, hasPreview: Bool)
    case albumPurchase(Album)
    case addToPlaylist(trackID: String, title: String)

    var id: String {
        switch self {
        case .lockedTrack(let track, _): "track-\(track.id)"
        case .albumPurchase(let album): "album-\(album.id)"
        case .addToPlaylist(let trackID, _): "playlist-\(trackID)"
        }
    }
}

/// Presentaciones a pantalla completa.
nonisolated enum Cover: String, Identifiable {
    case player
    case paywall
    /// Muro de pago o estado de la suscripción, según los derechos.
    case subscription

    var id: String { rawValue }
}

/// Única fuente de verdad de la navegación entre funcionalidades.
@Observable
final class AppRouter {
    var phase: AppPhase = .splash
    var selectedTab: AppTab = .home
    var paths: [AppTab: [Route]] = [:]
    var sheet: SheetDestination?
    var cover: Cover?

    /// Cobertura que se presentará cuando termine de cerrarse la hoja.
    private var pendingCover: Cover?
    /// Hoja que se presentará cuando termine de cerrarse la cobertura.
    private var pendingSheet: SheetDestination?

    func push(_ route: Route) {
        paths[selectedTab, default: []].append(route)
    }

    /// Cierra esa página, solo si sigue siendo la que está arriba.
    func pop(_ route: Route) {
        guard paths[selectedTab]?.last == route else { return }
        paths[selectedTab]?.removeLast()
    }

    /// SwiftUI no puede presentar sobre una hoja que se está cerrando, así que espera a `onDismiss`.
    func present(_ newCover: Cover) {
        if sheet == nil {
            cover = newCover
        } else {
            pendingCover = newCover
            sheet = nil
        }
    }

    /// El caso inverso: la hoja espera a que se cierre la cobertura.
    func present(sheet newSheet: SheetDestination) {
        pendingCover = nil
        if cover == nil {
            sheet = newSheet
        } else {
            pendingSheet = newSheet
            cover = nil
        }
    }

    func coverDidDismiss() {
        guard let pendingSheet else { return }
        self.pendingSheet = nil
        sheet = pendingSheet
    }

    func sheetDidDismiss() {
        guard let pendingCover else { return }
        self.pendingCover = nil
        cover = pendingCover
    }

    func enterApp() {
        phase = .main
    }

    func signOut() {
        phase = .auth
        selectedTab = .home
        paths = [:]
        sheet = nil
        pendingCover = nil
        pendingSheet = nil
        cover = nil
    }
}
