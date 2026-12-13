import Foundation

/// What macOS lets the panel see.
public enum PhotoAccess: Equatable, Sendable {
    case notAsked, all
    /// Only the photos the user chose.
    case some
    case refused
    /// Not the user's to change, for example on a managed Mac.
    case restricted

    public var canRead: Bool { self == .all || self == .some }
}

/// One photo or video, without its picture.
public struct PhotoItem: Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case photo, livePhoto, screenshot
        case video(seconds: Double)
    }

    public let id: String
    public let kind: Kind
    public let date: Date?
    public let isFavorite: Bool
    /// In pixels.
    public let width, height: Int
    /// Another value after an edit, so that an old picture is not shown for it.
    public let revision: Date?
    /// The source's own object for it.
    public let handle: (any Sendable)?

    public init(id: String, kind: Kind, date: Date?, isFavorite: Bool = false, width: Int, height: Int,
                revision: Date? = nil, handle: (any Sendable)? = nil) {
        self.id = id
        self.kind = kind
        self.date = date
        self.isFavorite = isFavorite
        self.width = width
        self.height = height
        self.revision = revision
        self.handle = handle
    }

    public var isVideo: Bool {
        if case .video = kind { true } else { false }
    }
}

extension PhotoItem: Equatable {
    public static func == (a: PhotoItem, b: PhotoItem) -> Bool {
        a.id == b.id && a.kind == b.kind && a.date == b.date && a.isFavorite == b.isFavorite
            && a.width == b.width && a.height == b.height && a.revision == b.revision
    }
}

/// The items of an album, oldest first. A library can have 100,000 of them, so they are made only when
/// asked for. Usable on any thread.
public protocol PhotoList: Sendable {
    /// Another value once anything in the list is different.
    var version: UUID { get }
    var count: Int { get }
    func item(at index: Int) -> PhotoItem
    func index(of id: PhotoItem.ID) -> Int?
    func dates(in range: Range<Int>) -> [Date?]
}

public struct PhotoAlbum: Identifiable, Equatable, Sendable {
    public enum ID: Hashable, Sendable {
        case all, favorites, videos, screenshots
        case album(String)
    }

    public let id: ID
    public let title: String
    public let count: Int
    public let isShared: Bool

    public init(id: ID, title: String, count: Int, isShared: Bool = false) {
        self.id = id
        self.title = title
        self.count = count
        self.isShared = isShared
    }

    public var isUsers: Bool {
        if case .album = id { true } else { false }
    }
}

public enum PhotoError: Error, Equatable, Sendable {
    /// The original is in iCloud and can't be fetched right now.
    case offline
    /// It is no longer in the library.
    case missing
    /// The library is on a disk that is away, or was moved.
    case libraryAway
    case diskFull
    case failed(String?)

    /// - Parameter photosDomain: PhotoKit's domain, which only the app knows.
    public init(_ error: NSError, photosDomain: String) {
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        self = switch (error.domain, error.code) {
        case (photosDomain, 3164), (photosDomain, 3169): .offline // network access required, network error
        case (photosDomain, 3114), (photosDomain, 3142), (photosDomain, 3143): .libraryAway // volume offline, moved, switched
        case (photosDomain, 3201): .missing // identifier not found
        case (photosDomain, 3305), (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)): .diskFull
        case (NSURLErrorDomain, let code) where code != NSURLErrorCancelled: .offline
        case ("CKErrorDomain", 3), ("CKErrorDomain", 4): .offline // network unavailable, network failure
        default: underlying.map { PhotoError($0, photosDomain: photosDomain) }.flatMap { if case .failed = $0 { nil } else { $0 } }
            ?? .failed(error.localizedDescription)
        }
    }

    public var message: String {
        switch self {
        case .offline: "The original is in iCloud, and it can’t be downloaded right now. Check the internet connection, then try again."
        case .missing: "This is no longer in your photo library."
        case .libraryAway: "Your photo library can’t be reached. If it is on an external disk, connect it, then try again."
        case .diskFull: "There isn’t enough free space on this Mac for it."
        case .failed(let reason): reason.map { "Photos couldn’t provide it. \($0)" } ?? "Photos couldn’t provide it."
        }
    }
}
