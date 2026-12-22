//
//  AniListRecommendations.swift
//  Aidoku
//
//  Looks up reader recommendations on AniList. Requests are anonymous, even if the AniList tracker is signed in.
//

import Foundation

actor AniListRecommendations {
    static let shared = AniListRecommendations()

    struct Recommendation: Identifiable, Hashable, Sendable {
        let id: Int
        let title: String
        let cover: String?
        let genres: [String]
        let status: String?
        let description: String?
        let url: URL?
    }

    private var cache: [String: [Recommendation]] = [:]

    /// Returns recommendations for a title, or nothing if AniList has no confident match for it.
    func recommendations(for title: String) async throws -> [Recommendation] {
        let key = Self.normalize(title)
        guard !key.isEmpty else { return [] }
        if let cached = cache[key] {
            return cached
        }

        var request = URLRequest(url: URL(string: "https://graphql.anilist.co")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(Query(query: Self.query, variables: ["search": Self.searchText(title)]))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let result = try Self.parse(data, title: title)
        cache[key] = result
        return result
    }
}

// MARK: - Matching
extension AniListRecommendations {
    static func parse(_ data: Data, title: String) throws -> [Recommendation] {
        let key = normalize(title)
        let media = try JSONDecoder().decode(Response.self, from: data).data.Page.media
        guard let match = media.first(where: { $0.names.contains { normalize($0) == key } }) else { return [] }

        return (match.recommendations?.nodes ?? []).compactMap { node in
            guard
                let item = node.mediaRecommendation,
                item.type == "MANGA",
                item.isAdult != true,
                (node.rating ?? 0) >= 0,
                let title = item.title.english ?? item.title.romaji
            else {
                return nil
            }
            return .init(
                id: item.id,
                title: title,
                cover: item.coverImage?.large,
                genres: item.genres ?? [],
                status: item.status.map { $0.replacingOccurrences(of: "_", with: " ").capitalized },
                description: item.description.map(plainText),
                url: item.siteUrl.flatMap { URL(string: $0) }
            )
        }
    }

    /// Removes notes that sources add, such as "[Official]" or "(Novel)".
    static func searchText(_ title: String) -> String {
        let stripped = title
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? title : stripped
    }

    static func normalize(_ title: String) -> String {
        searchText(title)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private static func plainText(_ html: String) -> String {
        html
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - API
extension AniListRecommendations {
    private struct Query: Encodable {
        let query: String
        let variables: [String: String]
    }

    private struct Response: Decodable {
        let data: ResponseData
    }

    // swiftlint:disable identifier_name
    private struct ResponseData: Decodable {
        let Page: Page
    }
    // swiftlint:enable identifier_name

    private struct Page: Decodable {
        let media: [Media]
    }

    private struct Media: Decodable {
        let title: Title
        let synonyms: [String]?
        let recommendations: Recommendations?

        var names: [String] {
            [title.english, title.romaji, title.native].compactMap { $0 } + (synonyms ?? [])
        }
    }

    private struct Title: Decodable {
        let english: String?
        let romaji: String?
        let native: String?
    }

    private struct Recommendations: Decodable {
        let nodes: [Node]?
    }

    private struct Node: Decodable {
        let rating: Int?
        let mediaRecommendation: Item?
    }

    private struct Item: Decodable {
        let id: Int
        let type: String?
        let isAdult: Bool?
        let title: Title
        let coverImage: Cover?
        let genres: [String]?
        let status: String?
        let description: String?
        let siteUrl: String?
    }

    private struct Cover: Decodable {
        let large: String?
    }

    private static let query = """
    query ($search: String) {
      Page(perPage: 8) {
        media(search: $search, type: MANGA) {
          title { english romaji native }
          synonyms
          recommendations(sort: [RATING_DESC], perPage: 20) {
            nodes {
              rating
              mediaRecommendation {
                id
                type
                isAdult
                title { english romaji native }
                coverImage { large }
                genres
                status
                description(asHtml: false)
                siteUrl
              }
            }
          }
        }
      }
    }
    """
}
