//
//  LibraryListView.swift
//  Aidoku
//
//  Exports the library list and imports cleaned-up tags.
//

import SwiftUI
import UniformTypeIdentifiers

struct LibraryListView: View {
    @AppStorage(AppSettings.library.exportsLibraryList.key) private var exportsList = true
    @AppStorage(AppSettings.library.showSavedShelf.key) private var showSavedShelf = true
    @AppStorage(AppSettings.library.showRecommendations.key) private var showRecommendations = true

    @State private var folderName: String?
    @State private var lastExport: Date?
    @State private var showFolderPicker = false
    @State private var showFilePicker = false
    @State private var showRestoreConfirm = false
    @State private var message: String?

    @EnvironmentObject private var path: NavigationCoordinator

    var body: some View {
        List {
            Section {
                Toggle("Export After Every Refresh", isOn: $exportsList)
                Button("Export Now") {
                    run {
                        "\(try await LibraryListManager.shared.export()) titles exported."
                    }
                }
                Button("Share List") {
                    share()
                }
            } header: {
                Text("Library List")
            } footer: {
                if let lastExport {
                    Text("Last exported \(lastExport.formatted(date: .abbreviated, time: .shortened)). It is also in the Files app, in this app\u{2019}s Library List folder.")
                } else {
                    Text("Not exported yet. It is also in the Files app, in this app\u{2019}s Library List folder.")
                }
            }

            Section {
                Button("Import Tags File") {
                    showFilePicker = true
                }
                Button("Paste Tags") {
                    let text = UIPasteboard.general.string ?? ""
                    run {
                        try await LibraryListManager.shared.importTags(from: Data(text.utf8)).message
                    }
                }
                Button("Restore Original Tags", role: .destructive) {
                    showRestoreConfirm = true
                }
            } header: {
                Text("Cleaned-Up Tags")
            } footer: {
                Text("A file named \u{201C}\(LibraryListManager.tagsFileName)\u{201D} in the Library List folder is picked up at the next refresh. Imported tags stay in place.")
            }

            Section {
                Toggle("Saved, Not Started", isOn: $showSavedShelf)
                Toggle("You Might Also Like", isOn: $showRecommendations)
            } header: {
                Text("Shelves on Title Pages")
            } footer: {
                Text("You Might Also Like sends the title you're viewing to AniList. It is skipped in incognito mode.")
            }

            Section {
                Button(folderName == nil ? "Choose Folder" : "Change Folder") {
                    showFolderPicker = true
                }
                if let folderName {
                    HStack {
                        Text("Folder")
                        Spacer()
                        Text(folderName).foregroundStyle(.secondary)
                    }
                    Button("Stop Using Folder", role: .destructive) {
                        Task {
                            await LibraryListManager.shared.removeFolder()
                            await update()
                        }
                    }
                }
            } header: {
                Text("Automatic Folder")
            } footer: {
                Text("Saves the list straight to a folder such as iCloud Drive. This may not work, depending on how the app was signed.")
            }
        }
        .navigationTitle("Library List")
        .task {
            await update()
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerView { url in
                run {
                    try await LibraryListManager.shared.setFolder(url)
                    return "The list was saved to \(url.lastPathComponent)."
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showFilePicker) {
            DocumentPickerView(allowedContentTypes: [.json]) { urls in
                guard let url = urls.first else { return }
                run {
                    guard let result = try await LibraryListManager.shared.importTagsIfPresent(from: url) else {
                        throw LibraryListManager.ListError.notTagsFile
                    }
                    return result.message
                }
            }
            .ignoresSafeArea()
        }
        .alert("Library List", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(NSLocalizedString("OK"), role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .confirmationDialogOrAlert(
            "Restore Original Tags",
            isPresented: $showRestoreConfirm,
            actions: {
                Button(NSLocalizedString("CANCEL"), role: .cancel) {}
                Button("Restore", role: .destructive) {
                    run {
                        "\(try await LibraryListManager.shared.restoreOriginalTags()) titles restored."
                    }
                }
            },
            message: {
                Text("Every title goes back to the tags it had before the first import.")
            }
        )
    }

    /// Runs an action and shows its result, or what went wrong.
    private func run(_ action: @escaping () async throws -> String) {
        Task {
            do {
                message = try await action()
            } catch {
                message = error.localizedDescription
            }
            await update()
        }
    }

    private func update() async {
        folderName = await LibraryListManager.shared.folderName
        let attributes = try? FileManager.default.attributesOfItem(atPath: LibraryListManager.listUrl.path)
        lastExport = attributes?[.modificationDate] as? Date
    }

    private func share() {
        Task {
            do {
                try await LibraryListManager.shared.export()
                await update()
                let controller = UIActivityViewController(activityItems: [LibraryListManager.listUrl], applicationActivities: nil)
                guard let sourceView = path.rootViewController?.view else { return }
                controller.popoverPresentationController?.sourceView = sourceView
                path.present(controller)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

private struct FolderPickerView: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void

        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}
