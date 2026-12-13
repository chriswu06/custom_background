import AppKit
import SwiftUI
import UnderlayCore

/// The grid of squares. A collection view, because it makes views only for what is on screen.
struct PhotoGridView: NSViewRepresentable {
    let model: PhotosModel
    let list: any PhotoList
    let sections: [PhotoSection]
    let showsMonths: Bool
    let size: Double
    let selection: PhotoItem.ID?

    func makeCoordinator() -> PhotoGridController { PhotoGridController(model: model) }
    func makeNSView(context: Context) -> NSScrollView { context.coordinator.scrollView }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.show(list, sections: sections, showsMonths: showsMonths, size: size)
        context.coordinator.select(selection)
    }

    static func dismantleNSView(_ view: NSScrollView, coordinator: PhotoGridController) { coordinator.end() }
}

@MainActor
final class PhotoGridController: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
    let scrollView = ResizingScrollView()
    private let model: PhotosModel
    private let collection = NSCollectionView()
    private let placement = PhotoPlacement()
    private var text = PhotoText.current

    private var list: (any PhotoList)?
    private var sections: [PhotoSection] = []
    private var showsMonths = false
    private var size = 0.0
    private var selection: PhotoItem.ID?
    private var layout: PhotoGridLayout { placement.layout }
    /// The thumbnails of the items around the visible ones are being prepared.
    private var prepared = 0..<0
    private var preparedPixels = 0
    /// Recent thumbnails, so that cells that are set up again don't flash.
    private let recent = NSCache<NSString, CGImage>()

    init(model: PhotosModel) {
        self.model = model
        super.init()
        recent.totalCostLimit = 128 << 20 // bytes
        collection.collectionViewLayout = placement
        collection.backgroundColors = [.clear]
        collection.isSelectable = false // the cells do it, since a click opens and a drag takes out
        collection.dataSource = self
        collection.delegate = self
        collection.register(PhotoCell.self, forItemWithIdentifier: PhotoCell.identifier)
        collection.register(PhotoSectionTitle.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: PhotoSectionTitle.identifier)
        collection.setAccessibilityLabel("Photos")
        scrollView.documentView = collection
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.onResize = { [weak self] in self?.refresh(isNew: false) }
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
    }

    func end() {
        NotificationCenter.default.removeObserver(self)
        visibleCells.forEach { $0.cancel() }
        prepare(0..<0)
    }

    // MARK: Content

    func show(_ list: any PhotoList, sections: [PhotoSection], showsMonths: Bool, size: Double) {
        let isNew = list.version != self.list?.version || showsMonths != self.showsMonths
        guard isNew || size != self.size || sections != self.sections else { return }
        let anchor = currentAnchor
        prepare(0..<0)
        text = .current
        (self.list, self.sections, self.showsMonths, self.size) = (list, sections, showsMonths, size)
        refresh(isNew: isNew, anchor: anchor)
    }

    private var top: Double { scrollView.contentView.bounds.minY }
    private var visibleHeight: Double { scrollView.contentView.bounds.height }

    /// The size everything is arranged for, and where it was scrolled to then. While the window changes its
    /// size, the scroll view already has the next one.
    private var arranged = (size: NSSize.zero, top: 0.0)
    /// What was in view before the first of several changes, such as the steps of the size slider. Each may
    /// have to move the grid a little, and that must not add up.
    private var keptAnchor: PhotoGridAnchor?
    private var isArranging = false

    private var currentAnchor: PhotoGridAnchor? {
        if let keptAnchor { return keptAnchor }
        guard let list, layout.count > 0, arranged.size.height > 0 else { return nil }
        return PhotoGridAnchor(layout: layout, list: list, top: arranged.top, visibleHeight: arranged.size.height)
    }

    /// Arranges everything for the current width, and keeps the same photos in view. At first those are the newest.
    private func refresh(isNew: Bool, anchor: PhotoGridAnchor? = nil) {
        guard let list, scrollView.contentSize.width > 0, scrollView.contentSize.height > 0 else { return }
        let new = PhotoGridLayout(sections: sections, width: scrollView.contentSize.width, size: size, margin: PanelMetrics.sidePadding)
        guard isNew || new != layout || anchor != nil || scrollView.contentSize != arranged.size else { return }
        let anchor = anchor ?? currentAnchor
        keptAnchor = anchor
        isArranging = true
        defer { isArranging = false }
        placement.layout = new
        model.layout = new
        if isNew || collection.numberOfSections != sections.count { collection.reloadData() }
        placement.invalidateLayout()
        collection.layoutSubtreeIfNeeded()
        let target = anchor?.top(in: new, list: list, visibleHeight: visibleHeight) ?? max(0, new.height - visibleHeight)
        scroll(to: target)
        arranged = (scrollView.contentSize, top)
        for cell in visibleCells { load(cell) } // another size
        updateVisible()
    }

    private func scroll(to y: Double) {
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    @objc private func scrolled() { updateVisible() }

    private func updateVisible() {
        if !isArranging, scrollView.contentSize == arranged.size, abs(top - arranged.top) > 0.5 {
            // The user scrolled.
            arranged.top = top
            keptAnchor = nil
        }
        let visible = layout.items(from: top, to: top + visibleHeight)
        model.visibleItems = visible
        // Again only after a third of a screen, since this is called for every step of a scroll.
        guard !visible.isEmpty, prepared.isEmpty || abs(visible.lowerBound - prepared.lowerBound - visible.count) > visible.count / 3
            || pixels != preparedPixels else { return }
        prepare(max(0, visible.lowerBound - visible.count)..<min(layout.count, visible.upperBound + visible.count))
    }

    private func prepare(_ range: Range<Int>) {
        guard let list else { return }
        let pixels = pixels, isSameSize = pixels == preparedPixels
        func items(_ indexes: [Int]) -> [PhotoItem] { indexes.filter { $0 < list.count }.map(list.item(at:)) }
        if isSameSize {
            model.source.prepare(items(range.filter { !prepared.contains($0) }), forget: items(prepared.filter { !range.contains($0) }), pixels: pixels)
        } else {
            model.source.prepare([], forget: items(Array(prepared)), pixels: preparedPixels)
            model.source.prepare(items(Array(range)), forget: [], pixels: pixels)
        }
        (prepared, preparedPixels) = (range, pixels)
    }

    /// In steps, so that a slightly different size doesn't need other thumbnails.
    private var pixels: Int {
        let wanted = layout.side * (scrollView.window?.backingScaleFactor ?? 2)
        return [160, 256, 384].first { Double($0) >= wanted } ?? 640
    }

    // MARK: Cells

    func numberOfSections(in collectionView: NSCollectionView) -> Int { layout.sections.count }
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { layout.sections[section].count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier: PhotoCell.identifier, for: path)
        if let cell = cell as? PhotoCell, let list {
            let index = layout.sections[path.section].start + path.item
            let item = list.item(at: index)
            cell.photo.show(item, isSelected: item.id == selection, text: text)
            cell.photo.actions = PhotoCellActions(
                open: { [weak self] in self?.open(item) }, copy: { [weak self] in self?.model.copy(item) },
                showInPhotos: { [weak self] in self?.model.showInPhotos(item) },
                drag: { [weak self] view, event, image in self?.drag(item, from: view, event, image) })
            load(cell)
        }
        return cell
    }

    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt indexPath: IndexPath) {
        (item as? PhotoCell)?.cancel()
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind, at path: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: PhotoSectionTitle.identifier, for: path)
        (view as? PhotoSectionTitle)?.text = text.title(of: layout.sections[path.section], byMonth: showsMonths)
        return view
    }

    private var visibleCells: [PhotoCell] { collection.visibleItems().compactMap { $0 as? PhotoCell } }

    private func load(_ cell: PhotoCell) {
        guard let item = cell.photo.item else { return }
        let pixels = pixels, key = "\(item.id) \(item.revision?.timeIntervalSinceReferenceDate ?? 0)" as NSString
        let known = recent.object(forKey: key)
        cell.photo.image = known
        cell.cancel()
        if let known, min(known.width, known.height) >= pixels { return }
        cell.request = model.source.thumbnail(of: item, pixels: pixels, shape: .square) { [weak self, weak cell] image in
            // A rough one must not replace a better one from before.
            if let known, known.width * known.height > image.width * image.height { return }
            self?.recent.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            if cell?.photo.item?.id == item.id { cell?.photo.image = image }
        }
    }

    // MARK: Selection

    func select(_ id: PhotoItem.ID?) {
        guard id != selection else { return }
        let isBack = selection == nil // from the large photo
        selection = id
        for cell in visibleCells { cell.photo.isSelected = cell.photo.item?.id == id && id != nil }
        guard id != nil, let index = model.selectedIndex, index < layout.count else { return }
        let frame = layout.frame(of: index)
        if isBack, frame.maxY > top, frame.minY < top + visibleHeight { return }
        // Only as far as needed, and with the title if it is in the first row.
        let section = layout.titleFrame(ofSection: layout.section(of: index))
        let start = frame.minY - section.maxY < 1 ? section.minY : frame.minY - PhotoGridLayout.spacing
        if start < top { scroll(to: start) } else if frame.maxY > top + visibleHeight { scroll(to: frame.maxY + PhotoGridLayout.spacing - visibleHeight) }
    }

    private func open(_ item: PhotoItem) {
        guard let index = list?.index(of: item.id) else { return }
        model.open(index)
    }

    private func drag(_ item: PhotoItem, from view: PhotoCellView, _ event: NSEvent, _ image: CGImage?) {
        PhotoDrag.begin(item, model: model, from: view, frame: view.bounds, event: event, image: image)
    }
}

/// Says when it got another size.
final class ResizingScrollView: NSScrollView {
    var onResize: () -> Void = {}

    override func setFrameSize(_ size: NSSize) {
        let changed = size != frame.size
        super.setFrameSize(size)
        if changed { onResize() }
    }
}

/// Puts the squares and titles where `PhotoGridLayout` says.
private final class PhotoPlacement: NSCollectionViewLayout {
    var layout = PhotoGridLayout(sections: [], width: 1, size: 100)

    override var collectionViewContentSize: NSSize {
        NSSize(width: collectionView?.enclosingScrollView?.contentSize.width ?? 0, height: layout.height)
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let sections = layout.sections(from: rect.minY, to: rect.maxY), items = layout.items(from: rect.minY, to: rect.maxY)
        return sections.map(title) + sections.flatMap { section in
            let range = layout.sections[section].range
            return items.clamped(to: range).map { square($0, at: IndexPath(item: $0 - range.lowerBound, section: section)) }
        }
    }

    override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard path.section < layout.sections.count, path.item < layout.sections[path.section].count else { return nil }
        return square(layout.sections[path.section].start + path.item, at: path)
    }

    override func layoutAttributesForSupplementaryView(ofKind kind: NSCollectionView.SupplementaryElementKind, at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        path.section < layout.sections.count ? title(path.section) : nil
    }

    override func shouldInvalidateLayout(forBoundsChange bounds: NSRect) -> Bool { false }

    private func square(_ index: Int, at path: IndexPath) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: path)
        attributes.frame = layout.frame(of: index)
        return attributes
    }

    private func title(_ section: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: section))
        attributes.frame = layout.titleFrame(ofSection: section)
        return attributes
    }
}
