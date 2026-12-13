import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A made-up photo library for demo mode and tests: drawn pictures and short generated videos.
@MainActor
public final class DemoPhotos: PhotoSource {
    public var access: PhotoAccess
    public var onChange: (() -> Void)?
    /// Makes everything that needs iCloud fail.
    public var isOffline = false
    /// What the user answers to macOS's question.
    public var answer = PhotoAccess.all

    private var library: DemoPhotoList
    private var lists: [PhotoAlbum.ID: DemoPhotoList] = [:]
    private var downloaded: Set<PhotoItem.ID> = []
    private let videos: PhotoFiles
    private let albumNames = ["Kitchen Ideas", "Lake Weekend", "Mountains"]

    public init(count: Int = 420, access: PhotoAccess = .all, newest: Date = Date(), files: PhotoFiles = PhotoFiles()) {
        self.access = access
        videos = files
        library = DemoPhotoList(numbers: Array(0..<count), newest: newest)
    }

    public func requestAccess() async { access = answer }
    public func stop() { videos.removeAll() }

    // MARK: Changes, for trying them out

    /// New photos at the end.
    public func add(_ count: Int = 1) {
        let next = (library.numbers.last ?? -1) + 1
        change { $0.numbers += next..<next + count }
    }

    public func remove(_ ids: Set<PhotoItem.ID>) {
        change { list in list.numbers.removeAll { ids.contains(DemoPhotoList.id($0)) } }
    }

    public func toggleFavorite(_ id: PhotoItem.ID) {
        change { $0.toggledFavorites.formSymmetricDifference([id]) }
    }

    public func edit(_ id: PhotoItem.ID) { change { $0.edits[id, default: 0] += 1 } }

    private func change(_ change: (inout DemoPhotoList) -> Void) {
        change(&library)
        library.version = UUID()
        lists = [:]
        onChange?()
    }

    // MARK: Albums

    public func albums() async -> [PhotoAlbum] {
        let builtIn: [(PhotoAlbum.ID, String)] = [(.all, "All Photos"), (.favorites, "Favorites"), (.videos, "Videos"), (.screenshots, "Screenshots")]
        var albums = builtIn.map { PhotoAlbum(id: $0.0, title: $0.1, count: found($0.0)?.count ?? 0) }
        for (index, name) in albumNames.enumerated() {
            let id = PhotoAlbum.ID.album(name)
            albums.append(PhotoAlbum(id: id, title: name, count: found(id)?.count ?? 0, isShared: index == 1))
        }
        return albums
    }

    public func list(of album: PhotoAlbum.ID) async -> (any PhotoList)? { found(album) }

    private func found(_ album: PhotoAlbum.ID) -> DemoPhotoList? {
        if album == .all { return library }
        if let list = lists[album] { return list }
        let wanted: (PhotoItem) -> Bool
        switch album {
        case .all: return library
        case .favorites: wanted = \.isFavorite
        case .videos: wanted = \.isVideo
        case .screenshots: wanted = { $0.kind == .screenshot }
        case .album(let name):
            guard let index = albumNames.firstIndex(of: name) else { return nil }
            wanted = { $0.width % 7 == index * 2 }
        }
        var list = library
        list.numbers = library.numbers.filter { wanted(library.item(number: $0)) }
        list.version = UUID()
        lists[album] = list
        return list
    }

    // MARK: Pictures

    public func thumbnail(of item: PhotoItem, pixels: Int, shape: PhotoShape, deliver: @escaping @MainActor (CGImage) -> Void) -> PhotoRequest {
        let drawing = DemoDrawing(item)
        let task = Task {
            guard let image = await drawing.image(pixels: pixels, shape: shape), !Task.isCancelled else { return }
            deliver(image)
        }
        return PhotoRequest { task.cancel() }
    }

    public func prepare(_ soon: [PhotoItem], forget: [PhotoItem], pixels: Int) {}

    public func picture(of item: PhotoItem, pixels: Int?, progress: @escaping PhotoProgress) async throws(PhotoError) -> CGImage {
        try await download(item, progress: progress)
        guard let image = await DemoDrawing(item).image(pixels: pixels ?? max(item.width, item.height), shape: .whole) else { throw .failed(nil) }
        return image
    }

    /// Every ninth original is in iCloud at first.
    private func download(_ item: PhotoItem, progress: PhotoProgress) async throws(PhotoError) {
        guard DemoPhotoList.number(item.id) % 9 == 4, !downloaded.contains(item.id) else { return }
        for step in 0..<20 {
            if isOffline { throw .offline }
            progress(Double(step) / 20)
            do { try await Task.sleep(for: .milliseconds(80)) } catch { throw .failed(nil) }
        }
        downloaded.insert(item.id)
    }

    // MARK: Videos and files

    public func movie(of item: PhotoItem, progress: @escaping PhotoProgress) async throws(PhotoError) -> PhotoMovie {
        try await download(item, progress: progress)
        guard let file = try? videos.place(for: "Video.mov") else { throw .diskFull }
        try await write(item, to: file)
        return PhotoMovie(asset: AVURLAsset(url: file))
    }

    public func writeMotion(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        try await write(item, to: file)
    }

    public func writeFile(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        try await download(item, progress: progress)
        if item.isVideo { return try await write(item, to: file) }
        guard let image = await DemoDrawing(item).image(pixels: max(item.width, item.height), shape: .whole),
              let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw .failed(nil) }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw .failed("The file couldn’t be written.") }
    }

    public func fileInfo(of item: PhotoItem) -> PhotoFileInfo {
        let name = "IMG_\(1000 + DemoPhotoList.number(item.id))"
        return item.isVideo ? PhotoFileInfo(name: name + ".mov", type: UTType.quickTimeMovie.identifier)
            : PhotoFileInfo(name: name + ".jpg", type: UTType.jpeg.identifier)
    }

    private func write(_ item: PhotoItem, to file: URL) async throws(PhotoError) {
        let seconds = if case .video(let seconds) = item.kind { min(seconds, 12) } else { 1.5 }
        do {
            try await DemoDrawing(item).writeMovie(seconds: seconds, to: file)
        } catch {
            throw .failed(error.localizedDescription)
        }
    }
}

/// Items made from their numbers when they are asked for, so that a library of any size costs nothing.
struct DemoPhotoList: PhotoList {
    var numbers: [Int]
    let newest: Date
    var version = UUID()
    var toggledFavorites: Set<PhotoItem.ID> = []
    var edits: [PhotoItem.ID: Int] = [:]

    init(numbers: [Int], newest: Date) {
        self.numbers = numbers
        self.newest = newest
        last = numbers.last ?? 0
    }

    private let last: Int
    var count: Int { numbers.count }

    static func id(_ number: Int) -> PhotoItem.ID { "demo-\(number)" }
    static func number(_ id: PhotoItem.ID) -> Int { Int(id.dropFirst(5)) ?? 0 }

    func item(at index: Int) -> PhotoItem { item(number: numbers[index]) }

    func index(of id: PhotoItem.ID) -> Int? {
        let number = Self.number(id)
        // The numbers go up.
        var low = 0, high = numbers.count
        while low < high {
            let middle = (low + high) / 2
            if numbers[middle] < number { low = middle + 1 } else { high = middle }
        }
        return low < numbers.count && numbers[low] == number ? low : nil
    }

    func dates(in range: Range<Int>) -> [Date?] { numbers[range].map(date) }

    func item(number: Int) -> PhotoItem {
        let id = Self.id(number)
        var random = DemoRandom(seed: UInt64(number))
        let kind: PhotoItem.Kind = switch number % 13 {
        case 3: .video(seconds: Double(4 + random.next(300)))
        case 6: .livePhoto
        case 8, 9: .screenshot
        default: .photo
        }
        let sizes = kind == .screenshot ? [(1440, 900), (1170, 2532)] : [(4032, 3024), (3024, 4032), (3840, 2160), (4000, 4000), (6000, 2000)]
        let (width, height) = sizes[random.next(sizes.count)]
        return PhotoItem(id: id, kind: kind, date: date(number), isFavorite: (number % 11 == 5) != toggledFavorites.contains(id),
                         width: width + number % 7, height: height, revision: edits[id].map { Date(timeIntervalSince1970: Double($0)) })
    }

    /// A few outings with many photos, and days with one or two.
    private func date(_ number: Int) -> Date? {
        let age = last - number
        let (outing, position) = age.quotientAndRemainder(dividingBy: 30)
        let days = outing * 9 + (position < 18 ? 0 : (position - 17) / 2)
        return newest.addingTimeInterval(-Double(days) * 86_400 - Double(position) * 240)
    }
}

/// The same numbers every time.
struct DemoRandom {
    private var state: UInt64
    init(seed: UInt64) { state = (seed &+ 1) &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next(_ limit: Int) -> Int {
        state = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        state = (state ^ (state >> 27)) &* 0x94D0_49BB_1331_11EB
        state ^= state >> 31
        return Int(state % UInt64(limit))
    }

    mutating func unit() -> Double { Double(next(10_000)) / 10_000 }
}
