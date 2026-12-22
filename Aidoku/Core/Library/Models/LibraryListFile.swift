//
//  LibraryListFile.swift
//  Aidoku
//
//  The two files that are exchanged when cleaning up tags outside of the app.
//

import Foundation

/// A list of every library title, rewritten after each library refresh.
struct LibraryListFile: Codable {
    static let currentFormat = "aidoku-library-list"

    struct Title: Codable {
        let source: String
        let id: String
        let title: String
        let authors: String?
        let artists: String?
        let status: String
        let format: String
        let tags: [String]
        /// True when the tags came from a tags file instead of the source.
        let tagsCleaned: Bool
        let sourceInstalled: Bool
        let categories: [String]
        let chapters: Int
        let chaptersRead: Int
        let lastRead: Date?
        let dateAdded: Date?
        let url: String?
        let description: String?
    }

    var format = Self.currentFormat
    var version = 1
    let exportedAt: Date
    let titles: [Title]
}

/// Cleaned-up tags to apply to library titles.
struct LibraryTagsFile: Codable {
    static let currentFormat = "aidoku-library-tags"

    struct Title: Codable {
        let source: String
        let id: String
        let title: String?
        let tags: [String]

        var identifier: MangaIdentifier {
            .init(sourceKey: source, mangaKey: id)
        }

        /// The tags without surrounding spaces, blanks, or repeats that differ only by case.
        var normalizedTags: [String] {
            var seen: Set<String> = []
            return tags
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        }
    }

    let format: String
    let titles: [Title]

    /// Returns nil if the data isn't a tags file.
    static func decode(_ data: Data) -> Self? {
        guard
            let file = try? JSONDecoder().decode(Self.self, from: data),
            file.format == currentFormat
        else {
            return nil
        }
        return file
    }
}
