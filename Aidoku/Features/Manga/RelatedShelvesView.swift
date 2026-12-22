//
//  RelatedShelvesView.swift
//  Aidoku
//
//  Shelves on a title's page: unread titles from the library, and recommendations from AniList.
//

import AidokuRunner
import SwiftUI

struct RelatedShelvesView: View {
    let manga: AidokuRunner.Manga

    @State private var saved: [SavedTitle] = []
    @State private var recommendations: [AniListRecommendations.Recommendation] = []
    @State private var selected: AniListRecommendations.Recommendation?

    @EnvironmentObject private var path: NavigationCoordinator

    private static let coverWidth: CGFloat = 96

    /// Tags that say what kind of comic a title is, which doesn't make two titles alike.
    private static let ignoredTags: Set<String> = [
        "manga", "manhwa", "manhua", "webtoon", "webtoons", "webcomic", "web comic", "novel", "doujinshi",
        "long strip", "full color", "adaptation"
    ]

    struct SavedTitle: Identifiable, Sendable {
        let manga: AidokuRunner.Manga
        let sharedTags: Int

        var id: MangaIdentifier { manga.identifier }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !saved.isEmpty {
                shelf(title: "Saved, Not Started") {
                    ForEach(saved) { item in
                        Button {
                            path.push(MangaViewController(manga: item.manga, parent: path.rootViewController))
                        } label: {
                            cell(
                                source: SourceManager.shared.store.source(for: item.manga.sourceKey),
                                cover: item.manga.cover,
                                title: item.manga.title,
                                subtitle: item.sharedTags == 1 ? "1 shared tag" : "\(item.sharedTags) shared tags"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !recommendations.isEmpty {
                shelf(title: "You Might Also Like") {
                    ForEach(recommendations) { item in
                        Button {
                            selected = item
                        } label: {
                            cell(cover: item.cover, title: item.title, subtitle: item.genres.first ?? "")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        // tags arrive after the page opens, and decide the order
        .task(id: manga.tags) {
            await loadSaved()
        }
        .task(id: manga.identifier) {
            await loadRecommendations()
        }
        .sheet(item: $selected) { item in
            RecommendationView(recommendation: item) {
                selected = nil
                (path.rootViewController?.tabBarController as? TabBarController)?.search(for: item.title)
            }
        }
    }

    private func shelf<Content: View>(title: String, @ContentBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    content()
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.bottom, 20)
    }

    private func cell(source: AidokuRunner.Source? = nil, cover: String?, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MangaCoverView(
                source: source,
                coverImage: cover ?? "",
                width: Self.coverWidth,
                height: Self.coverWidth * 3/2,
                downsampleWidth: Self.coverWidth * 3
            )
            Text(title)
                .font(.footnote)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: Self.coverWidth, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension RelatedShelvesView {
    private func loadSaved() async {
        guard AppSettings.library.showSavedShelf.get() else {
            saved = []
            return
        }
        let identifier = manga.identifier
        let tags = Set((manga.tags ?? []).map { $0.lowercased() }).subtracting(Self.ignoredTags)
        let sourceKeys = await Set(SourceManager.shared.getLoadedSources().map { $0.key })

        let result = await CoreDataManager.shared.container.performBackgroundTask { @Sendable context in
            CoreDataManager.shared.getLibraryManga(context: context)
                .compactMap { $0.manga }
                .filter { $0.identifier != identifier && sourceKeys.contains($0.sourceId) }
                .map { SavedTitle(
                    manga: $0.toNewManga(),
                    sharedTags: tags.intersection(($0.tags ?? []).map { $0.lowercased() }).count
                ) }
                .filter { $0.sharedTags > 0 && !CoreDataManager.shared.hasHistory(mangaId: $0.id, context: context) }
                .sorted { ($1.sharedTags, $0.manga.title) < ($0.sharedTags, $1.manga.title) }
        }
        guard !Task.isCancelled else { return }
        saved = Array(result.prefix(12))
    }

    private func loadRecommendations() async {
        // the title is sent to AniList, so stay quiet in incognito mode
        guard
            AppSettings.library.showRecommendations.get(),
            !AppSettings.general.incognitoMode.get()
        else {
            recommendations = []
            return
        }
        do {
            let result = try await AniListRecommendations.shared.recommendations(for: manga.title)
            guard !Task.isCancelled else { return }
            recommendations = result
        } catch {
            LogManager.logger.error("Recommendations: \(error.localizedDescription)")
        }
    }
}

private struct RecommendationView: View {
    let recommendation: AniListRecommendations.Recommendation
    let onSearch: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    MangaCoverView(coverImage: recommendation.cover ?? "", width: 114, height: 171)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(recommendation.title)
                            .font(.title2.weight(.semibold))
                        if !recommendation.genres.isEmpty {
                            Text(recommendation.genres.joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let status = recommendation.status {
                            Text(status)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Button(action: onSearch) {
                    Text("Search My Sources")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .foregroundStyle(.white)
                        .background(Color.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                if let description = recommendation.description, !description.isEmpty {
                    Text(description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let url = recommendation.url {
                    Button("Open AniList Page") {
                        openURL(url)
                    }
                }
                Text("Recommendations from AniList")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
