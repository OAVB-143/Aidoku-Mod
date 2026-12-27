//
//  LibraryShelf.swift
//  Aidoku
//
//  The three shelves of the library, and the store that remembers their order, their sorts and what is on them.
//

import Foundation

enum LibraryShelf: String, CaseIterable, Codable, Sendable {
    case reading
    case planning
    case archive

    var title: String {
        switch self {
            case .reading: "Reading"
            case .planning: "Planning to Read"
            case .archive: "Archive"
        }
    }

    var systemImage: String {
        switch self {
            case .reading: "book"
            case .planning: "bookmark"
            case .archive: "archivebox"
        }
    }

    var emptyText: String {
        switch self {
            case .reading: "Titles you start reading land here."
            case .planning: "Titles you haven't started land here."
            case .archive: "Hold a title and drag it here."
        }
    }
}

struct LibraryShelfSort: Codable, Equatable, Sendable {
    /// Raw value of `LibraryViewModel.SortMethod`.
    var method: Int
    var ascending: Bool
}

/// Kept as one value in the library settings, so backups carry it.
struct LibraryShelfState: Codable, Equatable, Sendable {
    /// Raw values of the shelves, top to bottom.
    var order: [String] = []
    /// Sort of each shelf that was changed, by the raw value of the shelf.
    var sorts: [String: LibraryShelfSort] = [:]
    /// Raw value of the shelf that a title was put on by hand, by the title's identifier.
    var placements: [String: String] = [:]

    /// Every shelf exactly once, also when the stored order is missing one or names an unknown one.
    var shelves: [LibraryShelf] {
        var result: [LibraryShelf] = []
        for shelf in order.compactMap(LibraryShelf.init) + LibraryShelf.allCases where !result.contains(shelf) {
            result.append(shelf)
        }
        return result
    }

    /// Puts a shelf in the place of another one, and shifts the ones in between.
    mutating func move(_ shelf: LibraryShelf, to target: LibraryShelf) {
        var shelves = shelves
        guard
            shelf != target,
            let from = shelves.firstIndex(of: shelf),
            let to = shelves.firstIndex(of: target)
        else {
            return
        }
        shelves.remove(at: from)
        shelves.insert(shelf, at: to)
        order = shelves.map(\.rawValue)
    }

    mutating func migrate(from old: String, to new: String, copy: Bool) {
        guard old != new, let shelf = placements[old] else { return }
        placements[new] = shelf
        if !copy {
            placements.removeValue(forKey: old)
        }
    }
}

@MainActor
final class LibraryShelfStore {
    static let shared = LibraryShelfStore()

    private(set) var state = LibraryShelfState()

    private init() {
        reload()
    }

    /// Reads the stored value again, for when a backup was restored.
    func reload() {
        state = AppSettings.library.shelves.get()
            .flatMap { try? JSONDecoder().decode(LibraryShelfState.self, from: $0) } ?? LibraryShelfState()
    }

    func placement(of manga: MangaIdentifier) -> LibraryShelf? {
        state.placements[manga.description].flatMap(LibraryShelf.init)
    }

    /// A shelf that was never sorted uses the sort that the whole library had before.
    func sort(for shelf: LibraryShelf) -> LibraryShelfSort {
        state.sorts[shelf.rawValue] ?? LibraryShelfSort(
            method: AppSettings.library.sortOption.get(),
            ascending: AppSettings.library.sortAscending.get()
        )
    }

    func setSort(_ sort: LibraryShelfSort, for shelf: LibraryShelf) {
        state.sorts[shelf.rawValue] = sort
        save()
    }

    func place(_ manga: [MangaIdentifier], on shelf: LibraryShelf) {
        for id in manga {
            state.placements[id.description] = shelf.rawValue
        }
        save()
    }

    func move(_ shelf: LibraryShelf, to target: LibraryShelf) {
        state.move(shelf, to: target)
        save()
    }

    func migrate(from old: MangaIdentifier, to new: MangaIdentifier, copy: Bool) {
        state.migrate(from: old.description, to: new.description, copy: copy)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        AppSettings.library.shelves.set(data)
    }
}
