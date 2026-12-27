//
//  LibraryShelfHeader.swift
//  Aidoku
//
//  A wooden shelf board with a name plate, drawn above the titles of a shelf.
//

import UIKit

class LibraryShelfHeader: UICollectionReusableView {
    static let elementKind = "LibraryShelfHeader"
    static let boardHeight: CGFloat = 58
    static let emptyHeight: CGFloat = 122

    private(set) var shelf: LibraryShelf?

    private let board = LibraryShelfBoardView()
    private let plate = LibraryShelfPlateView()
    private let countLabel = UILabel()
    private let menuButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
        constrain()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configure() {
        addSubview(board)
        addSubview(plate)

        countLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        countLabel.textColor = UIColor(red: 0.95, green: 0.88, blue: 0.77, alpha: 1)
        addSubview(countLabel)

        menuButton.setImage(
            UIImage(
                systemName: "arrow.up.arrow.down",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            ),
            for: .normal
        )
        menuButton.tintColor = UIColor(red: 1, green: 0.93, blue: 0.83, alpha: 1)
        menuButton.backgroundColor = UIColor.black.withAlphaComponent(0.28)
        menuButton.layer.cornerRadius = 16
        menuButton.showsMenuAsPrimaryAction = true
        addSubview(menuButton)

        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 2
        addSubview(emptyLabel)
    }

    private func constrain() {
        for view in subviews {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        let front = board.frontCenterOffset

        NSLayoutConstraint.activate([
            board.topAnchor.constraint(equalTo: topAnchor),
            board.leadingAnchor.constraint(equalTo: leadingAnchor),
            board.trailingAnchor.constraint(equalTo: trailingAnchor),
            board.heightAnchor.constraint(equalToConstant: Self.boardHeight),

            plate.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 16),
            plate.centerYAnchor.constraint(equalTo: board.topAnchor, constant: front),

            countLabel.leadingAnchor.constraint(equalTo: plate.trailingAnchor, constant: 10),
            countLabel.centerYAnchor.constraint(equalTo: plate.centerYAnchor),

            menuButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -16),
            menuButton.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
            menuButton.widthAnchor.constraint(equalToConstant: 32),
            menuButton.heightAnchor.constraint(equalToConstant: 32),

            emptyLabel.topAnchor.constraint(equalTo: board.bottomAnchor, constant: 14),
            emptyLabel.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 16),
            emptyLabel.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -16)
        ])
    }

    func configure(shelf: LibraryShelf, count: Int, menu: UIMenu) {
        self.shelf = shelf
        plate.text = shelf.title
        countLabel.text = "\(count)"
        countLabel.accessibilityLabel = count == 1 ? "1 title" : "\(count) titles"
        menuButton.menu = menu
        menuButton.accessibilityLabel = "Sort \(shelf.title)"
        emptyLabel.text = shelf.emptyText
        emptyLabel.isHidden = count > 0
    }

    /// Shows that a dragged title or shelf would land here.
    func setTargeted(_ targeted: Bool) {
        board.layer.borderWidth = targeted ? 2 : 0
        board.layer.borderColor = tintColor.cgColor
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        setTargeted(false)
    }
}

/// The board, seen slightly from above: a narrow top side, the front edge, and its shadow.
private class LibraryShelfBoardView: UIView {
    private let topHeight: CGFloat = 10
    private let shadowHeight: CGFloat = 6

    var frontCenterOffset: CGFloat {
        topHeight + (LibraryShelfHeader.boardHeight - topHeight - shadowHeight) / 2
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let front = CGRect(x: 0, y: topHeight, width: bounds.width, height: bounds.height - topHeight - shadowHeight)

        // top side, narrower at the back
        context.saveGState()
        context.move(to: CGPoint(x: 12, y: 0))
        context.addLine(to: CGPoint(x: bounds.width - 12, y: 0))
        context.addLine(to: CGPoint(x: bounds.width, y: topHeight))
        context.addLine(to: CGPoint(x: 0, y: topHeight))
        context.closePath()
        context.clip()
        fill(
            CGRect(x: 0, y: 0, width: bounds.width, height: topHeight),
            from: UIColor(red: 0.29, green: 0.18, blue: 0.11, alpha: 1),
            to: UIColor(red: 0.48, green: 0.32, blue: 0.20, alpha: 1),
            in: context
        )
        context.restoreGState()

        // front edge
        context.saveGState()
        context.clip(to: front)
        fill(
            front,
            from: UIColor(red: 0.63, green: 0.42, blue: 0.26, alpha: 1),
            to: UIColor(red: 0.39, green: 0.24, blue: 0.14, alpha: 1),
            in: context
        )
        drawGrain(in: front, context: context)
        context.restoreGState()

        UIColor(red: 0.79, green: 0.56, blue: 0.38, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: front.minY, width: bounds.width, height: 1))
        UIColor(red: 0.23, green: 0.14, blue: 0.08, alpha: 1).setFill()
        context.fill(CGRect(x: 0, y: front.maxY - 1, width: bounds.width, height: 1))

        // shadow on the wall behind the titles
        fill(
            CGRect(x: 0, y: front.maxY, width: bounds.width, height: shadowHeight),
            from: UIColor.black.withAlphaComponent(0.45),
            to: UIColor.black.withAlphaComponent(0),
            in: context
        )
    }

    /// Long, slightly wavy lines. They are the same on every draw.
    private func drawGrain(in rect: CGRect, context: CGContext) {
        for line in 0..<9 {
            let offset = CGFloat(line)
            let y = rect.minY + 3 + offset * 4.9
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX, y: y))
            for x in stride(from: rect.minX, through: rect.maxX + 12, by: 12) {
                path.addLine(to: CGPoint(x: x, y: y + sin(x / (46 + offset * 7) + offset * 1.7) * 1.6))
            }
            path.lineWidth = line.isMultiple(of: 3) ? 1.1 : 0.6
            UIColor(red: 0.20, green: 0.11, blue: 0.05, alpha: line.isMultiple(of: 2) ? 0.20 : 0.12).setStroke()
            path.stroke()
        }
    }

    private func fill(_ rect: CGRect, from start: UIColor, to end: UIColor, in context: CGContext) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [start.cgColor, end.cgColor] as CFArray,
            locations: nil
        ) else {
            return
        }
        context.saveGState()
        context.clip(to: rect)
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: rect.minY),
            end: CGPoint(x: 0, y: rect.maxY),
            options: []
        )
        context.restoreGState()
    }
}

/// The brass plate with the name of the shelf.
private class LibraryShelfPlateView: UIView {
    private let label = UILabel()

    var text: String? {
        get { label.text }
        set { label.text = newValue }
    }

    // swiftlint:disable:next static_over_final_class
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)

        if let gradient = layer as? CAGradientLayer {
            gradient.colors = [
                UIColor(red: 0.94, green: 0.86, blue: 0.68, alpha: 1).cgColor,
                UIColor(red: 0.79, green: 0.65, blue: 0.40, alpha: 1).cgColor
            ]
        }
        layer.cornerRadius = 4
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 1
        layer.shadowOffset = CGSize(width: 0, height: 1)
        isUserInteractionEnabled = false

        label.font = .systemFont(ofSize: 16, weight: .bold)
        label.textColor = UIColor(red: 0.23, green: 0.15, blue: 0.07, alpha: 1)
        label.accessibilityTraits = .header
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -13)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
