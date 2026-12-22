//
//  LibraryListManager.swift
//  Aidoku
//
//  Exports the library as a readable list, and applies cleaned-up tags made from it.
//

import CoreData
import Foundation

actor LibraryListManager {
    static let shared = LibraryListManager()

    static let listFileName = "Aidoku Library.json"
    static let tagsFileName = "Aidoku Tags.json"

    /// Inside the app's documents folder, which the Files app shows under On My iPhone.
    static let directory = FileManager.default.documentDirectory.appendingPathComponent("Library List", isDirectory: true)
    static var listUrl: URL { directory.appendingPathComponent(listFileName) }
    private static var originalTagsUrl: URL { directory.appendingPathComponent("Original Tags.json") }

    private static let folderBookmarkKey = "Data.libraryListFolder"
    private static let lastTagsKey = "Data.libraryListLastTags"

    enum ListError: LocalizedError {
        case folderUnavailable
        case notTagsFile

        var errorDescription: String? {
            switch self {
                case .folderUnavailable: "The folder can't be opened. Choose it again."
                case .notTagsFile: "This isn't a tags file."
            }
        }
    }

    struct ImportResult: Equatable, Sendable {
        var updated = 0
        var unchanged = 0
        var notInLibrary = 0

        var message: String {
            var parts = ["\(updated) updated", "\(unchanged) already up to date"]
            if notInLibrary > 0 {
                parts.append("\(notInLibrary) not in your library")
            }
            return parts.joined(separator: ", ") + "."
        }
    }
}

// MARK: - Refreshing
extension LibraryListManager {
    /// Called at the end of every library refresh.
    func libraryRefreshed() async {
        do {
            try await applyTagsFromFolders()
        } catch {
            LogManager.logger.error("Library list: couldn't read tags: \(error.localizedDescription)")
        }
        guard AppSettings.library.exportsLibraryList.get() else { return }
        do {
            try await export()
        } catch {
            LogManager.logger.error("Library list: export failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Exporting
extension LibraryListManager {
    /// Rewrites the list in the app's documents, then in the chosen folder if there is one.
    @discardableResult
    func export() async throws -> Int {
        let file = await makeList()
        let data = try Self.encoder.encode(file)

        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try data.write(to: Self.listUrl, options: .atomic)

        if hasFolder {
            try withFolder { folder in
                try Self.coordinatedWrite(data, to: folder.appendingPathComponent(Self.listFileName))
            }
        }
        return file.titles.count
    }

    private func makeList() async -> LibraryListFile {
        let sourceKeys = await Set(SourceManager.shared.getLoadedSources().map { $0.key })
        let titles = await CoreDataManager.shared.container.performBackgroundTask { @Sendable context in
            CoreDataManager.shared.getLibraryManga(context: context).compactMap { libraryObject -> LibraryListFile.Title? in
                guard let manga = libraryObject.manga else { return nil }

                let readRequest = HistoryObject.fetchRequest()
                readRequest.predicate = NSPredicate(
                    format: "mangaId == %@ AND sourceId == %@ AND completed == true",
                    manga.id, manga.sourceId
                )
                let chaptersRead = (try? context.count(for: readRequest)) ?? 0
                let categories = (libraryObject.categories?.allObjects as? [CategoryObject]) ?? []

                return .init(
                    source: manga.sourceId,
                    id: manga.id,
                    title: manga.title,
                    authors: manga.author,
                    artists: manga.artist,
                    status: Self.statusName(manga.status),
                    format: Self.formatName(manga.viewer),
                    tags: manga.tags ?? [],
                    tagsCleaned: EditedKeys(rawValue: manga.editedKeys).contains(.tags),
                    sourceInstalled: sourceKeys.contains(manga.sourceId),
                    categories: categories.compactMap { $0.title }.sorted(),
                    chapters: manga.chapters?.count ?? 0,
                    chaptersRead: chaptersRead,
                    // the database fills in the date a title was added, even if it was never read
                    lastRead: chaptersRead > 0 ? libraryObject.lastRead : nil,
                    dateAdded: libraryObject.dateAdded,
                    url: manga.url,
                    description: manga.desc
                )
            }
        }
        return .init(
            exportedAt: .now,
            titles: titles.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        )
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static func statusName(_ value: Int16) -> String {
        switch PublishingStatus(rawValue: Int(value)) ?? .unknown {
            case .ongoing: "ongoing"
            case .completed: "completed"
            case .cancelled: "cancelled"
            case .hiatus: "hiatus"
            default: "unknown"
        }
    }

    private static func formatName(_ value: Int16) -> String {
        switch MangaViewer(rawValue: Int(value)) ?? .defaultViewer {
            case .rtl: "right to left"
            case .ltr: "left to right"
            case .vertical: "vertical"
            case .scroll: "long strip"
            default: "unknown"
        }
    }
}

// MARK: - Tags
extension LibraryListManager {
    /// Imports a tags file. Returns nil if the file is something else, such as a backup.
    func importTagsIfPresent(from url: URL) async throws -> ImportResult? {
        let secured = url.startAccessingSecurityScopedResource()
        let data = try? Data(contentsOf: url)
        if secured {
            url.stopAccessingSecurityScopedResource()
        }
        guard let data, let file = LibraryTagsFile.decode(data) else { return nil }
        return try await apply(file)
    }

    func importTags(from data: Data) async throws -> ImportResult {
        guard let file = LibraryTagsFile.decode(data) else { throw ListError.notTagsFile }
        return try await apply(file)
    }

    /// Applies the tags file in the app's own folder or the chosen one, unless that exact file was already applied.
    private func applyTagsFromFolders() async throws {
        var data = try? Data(contentsOf: Self.directory.appendingPathComponent(Self.tagsFileName))
        if data == nil, hasFolder {
            data = try withFolder { folder in
                try Self.coordinatedRead(folder.appendingPathComponent(Self.tagsFileName))
            }
        }
        guard
            let data,
            data != UserDefaults.standard.data(forKey: Self.lastTagsKey)
        else { return }
        _ = try await importTags(from: data)
        UserDefaults.standard.set(data, forKey: Self.lastTagsKey)
    }

    private func apply(_ file: LibraryTagsFile) async throws -> ImportResult {
        // the originals have to be on disk before anything is replaced
        try await saveOriginalTags(for: file.titles.map { $0.identifier })

        let result = try await CoreDataManager.shared.container.performBackgroundTask { @Sendable context in
            var result = ImportResult()
            for item in file.titles {
                let tags = item.normalizedTags
                guard !tags.isEmpty else { continue }
                guard let manga = CoreDataManager.shared.getLibraryManga(mangaId: item.identifier, context: context)?.manga else {
                    result.notInLibrary += 1
                    continue
                }
                var editedKeys = EditedKeys(rawValue: manga.editedKeys)
                if editedKeys.contains(.tags) && manga.tags == tags {
                    result.unchanged += 1
                    continue
                }
                manga.tags = tags
                // keeps the next refresh from replacing these with the source's tags
                editedKeys.insert(.tags)
                manga.editedKeys = editedKeys.rawValue
                result.updated += 1
            }
            if context.hasChanges {
                try context.save()
            }
            return result
        }

        NotificationCenter.default.post(name: .updateLibrary, object: nil)
        return result
    }

    /// Puts back the tags that each title had before a tags file was applied.
    func restoreOriginalTags() async throws -> Int {
        let originals = try loadOriginalTags()
        let count = try await CoreDataManager.shared.container.performBackgroundTask { @Sendable context in
            var count = 0
            for item in originals {
                guard let manga = CoreDataManager.shared.getLibraryManga(mangaId: item.identifier, context: context)?.manga else {
                    continue
                }
                manga.tags = item.tags
                var editedKeys = EditedKeys(rawValue: manga.editedKeys)
                editedKeys.remove(.tags)
                manga.editedKeys = editedKeys.rawValue
                count += 1
            }
            if context.hasChanges {
                try context.save()
            }
            return count
        }
        NotificationCenter.default.post(name: .updateLibrary, object: nil)
        return count
    }

    private func saveOriginalTags(for identifiers: [MangaIdentifier]) async throws {
        var originals = try loadOriginalTags()
        let known = Set(originals.map { $0.identifier })
        let new = await CoreDataManager.shared.container.performBackgroundTask { @Sendable context in
            Set(identifiers).subtracting(known).compactMap { identifier -> LibraryTagsFile.Title? in
                guard
                    let manga = CoreDataManager.shared.getLibraryManga(mangaId: identifier, context: context)?.manga,
                    !EditedKeys(rawValue: manga.editedKeys).contains(.tags)
                else {
                    return nil
                }
                return .init(source: manga.sourceId, id: manga.id, title: manga.title, tags: manga.tags ?? [])
            }
        }
        guard !new.isEmpty else { return }
        originals += new
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try Self.encoder.encode(originals).write(to: Self.originalTagsUrl, options: .atomic)
    }

    private func loadOriginalTags() throws -> [LibraryTagsFile.Title] {
        guard FileManager.default.fileExists(atPath: Self.originalTagsUrl.path) else { return [] }
        return try JSONDecoder().decode([LibraryTagsFile.Title].self, from: Data(contentsOf: Self.originalTagsUrl))
    }
}

// MARK: - Folder
extension LibraryListManager {
    var hasFolder: Bool {
        UserDefaults.standard.data(forKey: Self.folderBookmarkKey) != nil
    }

    var folderName: String? {
        try? withFolder { $0.lastPathComponent }
    }

    /// Remembers a folder, such as one in iCloud Drive, and writes the list to it.
    func setFolder(_ url: URL) async throws {
        let secured = url.startAccessingSecurityScopedResource()
        defer {
            if secured {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let previous = UserDefaults.standard.data(forKey: Self.folderBookmarkKey)
        try UserDefaults.standard.set(url.bookmarkData(), forKey: Self.folderBookmarkKey)
        do {
            try await export()
        } catch {
            // don't keep a folder that can't be written to
            UserDefaults.standard.set(previous, forKey: Self.folderBookmarkKey)
            throw error
        }
    }

    func removeFolder() {
        UserDefaults.standard.removeObject(forKey: Self.folderBookmarkKey)
    }

    private func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.folderBookmarkKey) else {
            throw ListError.folderUnavailable
        }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else {
            throw ListError.folderUnavailable
        }
        let secured = url.startAccessingSecurityScopedResource()
        defer {
            if secured {
                url.stopAccessingSecurityScopedResource()
            }
        }
        if isStale, let newBookmark = try? url.bookmarkData() {
            UserDefaults.standard.set(newBookmark, forKey: Self.folderBookmarkKey)
        }
        return try body(url)
    }

    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { url in
            result = Result { try data.write(to: url) }
        }
        if let coordinationError {
            throw coordinationError
        }
        try result.get()
    }

    /// Returns nil if there is no file. Waits for iCloud to download the newest copy.
    private static func coordinatedRead(_ url: URL) throws -> Data? {
        var coordinationError: NSError?
        var result: Result<Data?, Error> = .success(nil)
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { url in
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError {
            if coordinationError.code == NSFileReadNoSuchFileError {
                return nil
            }
            throw coordinationError
        }
        return try result.get()
    }
}
