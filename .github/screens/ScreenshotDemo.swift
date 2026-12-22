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
            if await SourceManager.shared.source(for: LocalSourceRunner.sourceKey) == nil {
                await SourceManager.shared.createCustomSource(.local)
            }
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
                case "detail":
                    do {
                        let items = try await AniListRecommendations.shared.recommendations(for: titles[0].title)
                        print("DEMO recommendations: \(items.count)")
                        if let item = items.first {
                            navigation.present(
                                UIHostingController(rootView: RecommendationView(recommendation: item) {}),
                                animated: false
                            )
                        }
                    } catch {
                        print("DEMO recommendations failed: \(error)")
                    }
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
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            let ready = FileManager.default.documentDirectory.appendingPathComponent("ready-\(screen)")
            try? Data().write(to: ready)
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
        let covers = FileManager.default.documentDirectory.appendingPathComponent("Covers")
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        let titles = data.enumerated().map { index, item in
            let (title, tags) = item
            try? drawCover(title, hue: CGFloat(index) / 5).write(to: covers.appendingPathComponent("demo\(index).png"))
            return AidokuRunner.Manga(
                sourceKey: LocalSourceRunner.sourceKey,
                key: title,
                title: title,
                cover: "aidoku-image:///Covers/demo\(index).png",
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

    private static func drawCover(_ title: String, hue: CGFloat) -> Data {
        let size = CGSize(width: 300, height: 450)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor(hue: hue, saturation: 0.55, brightness: 0.45, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            (title as NSString).draw(
                in: CGRect(x: 24, y: 40, width: 252, height: 300),
                withAttributes: [.font: UIFont.systemFont(ofSize: 44, weight: .heavy), .foregroundColor: UIColor.white]
            )
        }
    }
}
