import AcervoKit
import Observation
import SwiftUI

enum LibraryScope: Hashable {
    case all, favorites, later, archive, trash
    case kind(ItemKind), collection(UUID), tag(String)
}

enum Place: Hashable {
    case scope(LibraryScope), feeds, feed(UUID), collections, search, catalogs
}

enum Route: Hashable {
    case item(UUID)
    case reader(UUID)
    case entry(String)
    case scope(LibraryScope)
    case feed(UUID)
}

/// What to look for, and where, when a catalog opens.
struct CatalogQuery: Hashable { var catalog: Catalog?; var text = "" }

enum AppTab: Hashable { case library, feeds, collections, search }

enum SheetKind: Identifiable, Hashable {
    case add(text: String?)
    case catalog(CatalogQuery)
    case editCollection(UUID?)
    case editSmart(UUID?)
    case shareCollection(UUID)
    case ask(UUID?)
    case addFeed
    case importer
    case settings
    case libraryCard
    case rediscover
    case nowPlaying
    case paywall(ProFeature)
    var id: Self { self }
}

@Observable
final class Router {
    var isCompact = true
    var tab: AppTab = .library { didSet { if tab == oldValue { popToRoot() } } }
    var place: Place? = .scope(.all) { didSet { if place != oldValue { widePath = [] } } }
    var paths: [AppTab: [Route]] = [:]
    var widePath: [Route] = []
    var sheet: SheetKind?
    var searchText = ""
    /// Handed to the catalog screen of the wide layout, which stays in place while the person comes and goes.
    var catalogQuery = CatalogQuery()
    /// Goes up each time the Mac panel opens, so its field takes the keyboard again.
    var trayOpens = 0
    var isSelecting = false
    var selection: Set<UUID> = []

    var activePath: [Route] { isCompact ? paths[tab] ?? [] : widePath }

    func path(for tab: AppTab) -> Binding<[Route]> { Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 } }

    func push(_ route: Route) {
        guard activePath.last != route else { return }
        if isCompact { paths[tab, default: []].append(route) } else { widePath.append(route) }
    }

    func pop() { if isCompact { _ = paths[tab]?.popLast() } else { _ = widePath.popLast() } }
    func popToRoot() { if isCompact { paths[tab] = [] } else { widePath = [] } }

    func show(_ scope: LibraryScope) {
        endSelecting()
        if isCompact { push(.scope(scope)) } else { place = .scope(scope) }
    }

    func openCatalog(_ catalog: Catalog? = nil, text: String = "") {
        let q = CatalogQuery(catalog: catalog, text: text)
        if isCompact { sheet = .catalog(q) } else { sheet = nil; catalogQuery = q; place = .catalogs; widePath = [] }
    }

    /// From outside the app: lands on the item with the library underneath.
    func reveal(_ id: UUID) {
        sheet = nil
        if isCompact { tab = .library; paths[.library] = [.item(id)] } else { place = .scope(.all); widePath = [.item(id)] }
    }

    /// The shelf on screen, so what is added there lands there.
    var currentScope: LibraryScope? {
        if case .scope(let s)? = activePath.last { return s }
        guard activePath.isEmpty else { return nil }
        if isCompact { return tab == .library ? .all : nil }
        if case .scope(let s)? = place { return s }
        return nil
    }

    func beginSelecting(with id: UUID? = nil) { isSelecting = true; selection = id.map { [$0] } ?? [] }
    func endSelecting() { isSelecting = false; selection = [] }
}
