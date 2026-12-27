//
//  LibraryViewController+Shelves.swift
//  Aidoku
//
//  Shelf boards, their menus, and dragging titles and shelves.
//

import UIKit

// MARK: - Boards
extension LibraryViewController {
    func makeShelfHeaderRegistration() -> UICollectionView.SupplementaryRegistration<LibraryShelfHeader> {
        UICollectionView.SupplementaryRegistration<LibraryShelfHeader>(
            elementKind: LibraryShelfHeader.elementKind
        ) { [weak self] header, _, indexPath in
            guard let self else { return }
            configure(header: header, at: indexPath.section)
            // hold the board to move the shelf
            if header.interactions.isEmpty {
                let interaction = UIDragInteraction(delegate: self)
                interaction.isEnabled = true // off by default on some iPhones
                header.addInteraction(interaction)
            }
        }
    }

    /// Counts, sorts and positions change without the board itself being replaced.
    func updateShelfHeaders() {
        let kind = LibraryShelfHeader.elementKind
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            if let header = collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? LibraryShelfHeader {
                configure(header: header, at: indexPath.section)
            }
        }
    }

    private func configure(header: LibraryShelfHeader, at section: Int) {
        guard let shelf = self.shelf(at: section) else { return }
        header.configure(
            shelf: shelf,
            count: dataSource.snapshot().numberOfItems(inSection: .shelf(shelf)),
            menu: makeShelfMenu(for: shelf)
        )
    }

    func shelf(at section: Int) -> LibraryShelf? {
        guard case let .shelf(shelf) = dataSource.snapshot().sectionIdentifiers[safe: section] else { return nil }
        return shelf
    }

    private func makeShelfMenu(for shelf: LibraryShelf) -> UIMenu {
        let method = viewModel.sortMethod(on: shelf)
        let ascending = viewModel.sortAscending(on: shelf)
        let shelves = viewModel.shelves
        let index = shelves.firstIndex(of: shelf) ?? 0

        let methods = LibraryViewModel.SortMethod.allCases.map { option in
            UIAction(title: option.title, state: option == method ? .on : .off) { [weak self] _ in
                self?.setSort(method: option, ascending: false, on: shelf)
            }
        }
        let directions = [false, true].map { option in
            UIAction(
                title: option ? method.ascendingTitle : method.descendingTitle,
                state: option == ascending ? .on : .off
            ) { [weak self] _ in
                self?.setSort(method: method, ascending: option, on: shelf)
            }
        }
        func moveAction(title: String, image: String, to target: LibraryShelf?) -> UIAction {
            UIAction(
                title: title,
                image: UIImage(systemName: image),
                attributes: target == nil ? .disabled : []
            ) { [weak self] _ in
                guard let target else { return }
                self?.move(shelf: shelf, to: target)
            }
        }

        return UIMenu(children: [
            UIMenu(title: "Sort \(shelf.title) by", options: .displayInline, children: methods),
            UIMenu(options: .displayInline, children: directions),
            UIMenu(options: .displayInline, children: [
                moveAction(title: "Move Shelf Up", image: "arrow.up", to: shelves[safe: index - 1]),
                moveAction(title: "Move Shelf Down", image: "arrow.down", to: shelves[safe: index + 1])
            ])
        ])
    }
}

// MARK: - Moving
extension LibraryViewController {
    func setSort(method: LibraryViewModel.SortMethod, ascending: Bool, on shelf: LibraryShelf) {
        Task {
            await viewModel.setSort(method: method, ascending: ascending, on: shelf)
            updateDataSource()
        }
    }

    func move(shelf: LibraryShelf, to target: LibraryShelf) {
        viewModel.move(shelf: shelf, to: target)
        updateDataSource()
    }

    func move(manga: [MangaIdentifier], to shelf: LibraryShelf) {
        guard !manga.isEmpty else { return }
        Task {
            await viewModel.move(manga: manga, to: shelf)
            updateDataSource()
        }
    }

    /// One action for each shelf, for the menu of a title and for the selection toolbar.
    func makeShelfActions(current: LibraryShelf?, handler: @escaping (LibraryShelf) -> Void) -> [UIAction] {
        viewModel.shelves.map { shelf in
            UIAction(
                title: shelf.title,
                image: UIImage(systemName: shelf.systemImage),
                state: shelf == current ? .on : .off
            ) { _ in
                handler(shelf)
            }
        }
    }

    func moveSelected(to shelf: LibraryShelf) {
        let manga = (collectionView.indexPathsForSelectedItems ?? []).compactMap { dataSource.itemIdentifier(for: $0)?.id }
        stopEditing()
        move(manga: manga, to: shelf)
    }
}

// MARK: - Dragging Titles
extension LibraryViewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        let selected = collectionView.indexPathsForSelectedItems ?? []
        let indexPaths = isEditing && selected.contains(indexPath) ? selected : [indexPath]
        return indexPaths.compactMap { makeDragItem(at: $0) }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        itemsForAddingTo session: UIDragSession,
        at indexPath: IndexPath,
        point: CGPoint
    ) -> [UIDragItem] {
        guard let item = makeDragItem(at: indexPath) else { return [] }
        let dragged = session.items.compactMap { $0.localObject as? MangaIdentifier }
        let isDragged = dragged.contains { $0 == item.localObject as? MangaIdentifier }
        return isDragged ? [] : [item]
    }

    func collectionView(_ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
        true
    }

    private func makeDragItem(at indexPath: IndexPath) -> UIDragItem? {
        guard let info = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = info.id
        return item
    }
}

// MARK: - Dragging Shelves
extension LibraryViewController: UIDragInteractionDelegate {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let shelf = (interaction.view as? LibraryShelfHeader)?.shelf else { return [] }
        let item = UIDragItem(itemProvider: NSItemProvider())
        item.localObject = shelf
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: any UIDragSession) -> Bool {
        true
    }
}

// MARK: - Dropping
extension LibraryViewController: UICollectionViewDropDelegate {
    func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
        session.localDragSession != nil
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        let section = shelfSection(at: session.location(in: collectionView))
        targetShelf(at: section)
        return UICollectionViewDropProposal(operation: section == nil ? .cancel : .move, intent: .unspecified)
    }

    func collectionView(_ collectionView: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
        targetShelf(at: nil)
        guard
            let section = shelfSection(at: coordinator.session.location(in: collectionView)),
            let target = shelf(at: section)
        else {
            return
        }
        let objects = coordinator.items.map { $0.dragItem.localObject }
        if let shelf = objects.first as? LibraryShelf {
            move(shelf: shelf, to: target)
        } else {
            // titles that are on this shelf already stay as they are
            let manga = objects.compactMap { $0 as? MangaIdentifier }.filter { viewModel.shelf(for: $0) != target }
            move(manga: manga, to: target)
        }
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidExit session: UIDropSession) {
        targetShelf(at: nil)
    }

    func collectionView(_ collectionView: UICollectionView, dropSessionDidEnd session: UIDropSession) {
        targetShelf(at: nil)
    }

    /// The shelf whose board is the closest one above the point.
    private func shelfSection(at point: CGPoint) -> Int? {
        let sections = dataSource.snapshot().numberOfSections
        guard sections > 0 else { return nil }
        return (0..<sections).last { section in
            let board = collectionView.layoutAttributesForSupplementaryElement(
                ofKind: LibraryShelfHeader.elementKind,
                at: IndexPath(item: 0, section: section)
            )
            return board.map { $0.frame.minY <= point.y } ?? false
        } ?? 0
    }

    private func targetShelf(at section: Int?) {
        let kind = LibraryShelfHeader.elementKind
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            (collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? LibraryShelfHeader)?
                .setTargeted(indexPath.section == section)
        }
    }
}
