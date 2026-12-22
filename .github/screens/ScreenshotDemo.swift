//
//  ScreenshotDemo.swift
//  Copied into the app only by the screenshot job. Fills an empty library with made-up titles and opens one screen.
//

import AidokuRunner
import SwiftUI

@MainActor
enum ScreenshotDemo {
    static func start(in window: UIWindow) {
        guard let screen = ProcessInfo.processInfo.environment["DEMO_SCREEN"] else { return }
        window.overrideUserInterfaceStyle = .dark
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let titles = await fillLibrary()
            guard
                let tabs = window.rootViewController as? UITabBarController,
                let navigation = tabs.selectedViewController as? UINavigationController
            else {
                print("DEMO no navigation controller")
                return
            }
            switch screen {
                case "title":
                    navigation.pushViewController(
                        MangaViewController(manga: titles[0], parent: navigation.topViewController),
                        animated: false
                    )
                case "settings":
                    let path = NavigationCoordinator(rootViewController: navigation)
                    navigation.pushViewController(
                        UIHostingController(rootView: LibraryListView().environmentObject(path)),
                        animated: false
                    )
                default:
                    break
            }
            await LibraryListManager.shared.libraryRefreshed()
            let text = try? String(contentsOf: LibraryListManager.listUrl, encoding: .utf8)
            print("DEMO list written: \(text?.count ?? 0) characters")
        }
    }

    private static func fillLibrary() async -> [AidokuRunner.Manga] {
        let data: [(String, [String])] = [
            ("Solo Leveling", ["Manhwa", "Action", "Fantasy", "Monsters", "System"]),
            ("The Glass Tower", ["Manhwa", "Action", "Fantasy", "System"]),
            ("Moonlit Courier", ["Manga", "Action", "Fantasy"]),
            ("Hollow Crown Academy", ["Manhwa", "Fantasy", "Monsters"]),
            ("Rust and Rain", ["Webcomic", "Action"])
        ]
        let titles = data.map { title, tags in
            AidokuRunner.Manga(
                sourceKey: LocalSourceRunner.sourceKey,
                key: title,
                title: title,
                authors: ["Demo Author"],
                description: "A made-up library entry, used only for screenshots.",
                tags: tags,
                status: .ongoing
            )
        }
        await CoreDataManager.shared.container.performBackgroundTask { context in
            for manga in titles where !CoreDataManager.shared.hasLibraryManga(mangaId: manga.identifier, context: context) {
                let chapters = (1...4).map {
                    AidokuRunner.Chapter(key: "\(manga.key)-\($0)", title: "Chapter \($0)", chapterNumber: Float($0))
                }
                CoreDataManager.shared.addToLibrary(manga: manga, chapters: chapters, context: context)
            }
            try? context.save()
        }
        NotificationCenter.default.post(name: .updateLibrary, object: nil)
        return titles
    }
}
