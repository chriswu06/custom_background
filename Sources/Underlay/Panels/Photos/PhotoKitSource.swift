import AppKit
import AVFoundation
import Photos
import os
import UnderlayCore

/// The user's photo library. It only ever reads. Made in the real app only, and the library is not touched
/// before macOS has given access: even watching it for changes would make macOS ask.
final class PhotoKitSource: PhotoSource {
    var onChange: (() -> Void)?

    /// Made for the first thumbnail, since nothing of PhotoKit but the question itself may come before access.
    private var manager: PHCachingImageManager?
    private let observer = PhotoKitObserver()
    private var isObserving = false
    private var changeReport: Task<Void, Never>?

    init() {
        observer.changed = { [weak self] in self?.libraryChanged() }
    }

    // MARK: Access

    /// Looking shows no prompt. macOS has no access for reading only, so this is the one that includes it.
    var access: PhotoAccess {
        let access: PhotoAccess = switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: .notAsked
        case .authorized: .all
        case .limited: .some
        case .restricted: .restricted
        case .denied: .refused
        @unknown default: .refused
        }
        if access.canRead, !isObserving {
            isObserving = true
            PHPhotoLibrary.shared().register(observer)
        }
        return access
    }

    func requestAccess() async {
        // macOS ends an app that asks without saying why. Only the bundled app says it.
        guard Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") != nil else { return }
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func stop() {
        changeReport?.cancel()
        if isObserving { PHPhotoLibrary.shared().unregisterChangeObserver(observer) }
        isObserving = false
        manager?.stopCachingImagesForAllAssets()
        manager = nil
    }

    /// A library that syncs changes many times a second.
    private func libraryChanged() {
        guard changeReport == nil else { return }
        changeReport = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            changeReport = nil
            onChange?()
        }
    }

    // MARK: Albums

    func albums() async -> [PhotoAlbum] { await PhotoKitAlbums.all() }

    func list(of album: PhotoAlbum.ID) async -> (any PhotoList)? { await observer.list(of: album) }

    // MARK: Thumbnails

    private func thumbnails() -> PHCachingImageManager {
        if let manager { return manager }
        let new = PHCachingImageManager()
        manager = new
        return new
    }

    private func thumbnailOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return options
    }

    func thumbnail(of item: PhotoItem, pixels: Int, shape: PhotoShape, deliver: @escaping @MainActor (CGImage) -> Void) -> PhotoRequest {
        guard let asset = item.handle as? PHAsset else { return PhotoRequest() }
        let manager = thumbnails()
        // Called at once for what is at hand, and later, on the main thread as a rule, for the rest.
        let id = manager.requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels),
                                      contentMode: shape == .square ? .aspectFill : .aspectFit, options: thumbnailOptions()) { @Sendable image, _ in
            guard let image = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            if Thread.isMainThread { MainActor.assumeIsolated { deliver(image) } } else { Task { @MainActor in deliver(image) } }
        }
        return PhotoRequest { manager.cancelImageRequest(id) }
    }

    func prepare(_ soon: [PhotoItem], forget: [PhotoItem], pixels: Int) {
        guard !soon.isEmpty || !forget.isEmpty else { return }
        let manager = thumbnails(), size = CGSize(width: pixels, height: pixels)
        // The options have to be the same as for the requests.
        manager.stopCachingImages(for: forget.compactMap { $0.handle as? PHAsset }, targetSize: size, contentMode: .aspectFill, options: thumbnailOptions())
        manager.startCachingImages(for: soon.compactMap { $0.handle as? PHAsset }, targetSize: size, contentMode: .aspectFill, options: thumbnailOptions())
    }

    // MARK: Originals

    func picture(of item: PhotoItem, pixels: Int?, progress: @escaping PhotoProgress) async throws(PhotoError) -> CGImage {
        guard let asset = item.handle as? PHAsset else { throw .missing }
        return try await PhotoKitRequests.picture(asset, pixels: pixels, progress: progress)
    }

    func movie(of item: PhotoItem, progress: @escaping PhotoProgress) async throws(PhotoError) -> PhotoMovie {
        guard let asset = item.handle as? PHAsset else { throw .missing }
        return try await PhotoKitRequests.movie(asset, progress: progress)
    }

    func writeMotion(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        guard let asset = item.handle as? PHAsset else { throw .missing }
        try await PhotoKitRequests.write(asset, to: file, progress: progress) { $0.indexOfMotion }
    }

    func writeFile(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        guard let asset = item.handle as? PHAsset else { throw .missing }
        try await PhotoKitRequests.write(asset, to: file, progress: progress) { $0.indexOfFile(forVideo: item.isVideo) }
    }

    func fileInfo(of item: PhotoItem) -> PhotoFileInfo {
        let resources = (item.handle as? PHAsset).map(PHAssetResource.assetResources(for:)) ?? []
        return resources.map(PhotoResource.init).fileInfo(forVideo: item.isVideo)
    }
}

// MARK: - Lists

/// PhotoKit loads the assets of a result in small portions when they are asked for.
private struct PhotoKitList: PhotoList {
    let version = UUID()
    let result: PHFetchResult<PHAsset>

    var count: Int { result.count }
    func item(at index: Int) -> PhotoItem { PhotoItem(result.object(at: index)) }

    func index(of id: PhotoItem.ID) -> Int? {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced] // shared albums too
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject else { return nil }
        let index = result.index(of: asset)
        return index == NSNotFound ? nil : index
    }

    func dates(in range: Range<Int>) -> [Date?] { result.objects(at: IndexSet(integersIn: range)).map(\.creationDate) }
}

private extension PhotoItem {
    init(_ asset: PHAsset) {
        let kind: Kind = if asset.mediaType == .video {
            .video(seconds: asset.duration)
        } else if asset.mediaSubtypes.contains(.photoLive) {
            .livePhoto
        } else if asset.mediaSubtypes.contains(.photoScreenshot) {
            .screenshot
        } else {
            .photo
        }
        self.init(id: asset.localIdentifier, kind: kind, date: asset.creationDate, isFavorite: asset.isFavorite,
                  width: asset.pixelWidth, height: asset.pixelHeight, revision: asset.modificationDate, handle: asset)
    }
}

private enum PhotoKitAlbums {
    /// Hidden photos are left out by default. Recently Deleted is not among what PhotoKit hands out.
    private static func options(_ predicate: NSPredicate? = nil) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = predicate
        return options
    }

    /// Nil if the album is gone.
    static func assets(of album: PhotoAlbum.ID) -> PHFetchResult<PHAsset>? {
        switch album {
        case .all: return PHAsset.fetchAssets(with: options())
        case .favorites: return PHAsset.fetchAssets(with: options(NSPredicate(format: "favorite == YES")))
        case .videos: return PHAsset.fetchAssets(with: .video, options: options())
        case .screenshots:
            let screenshot = PHAssetMediaSubtype.photoScreenshot.rawValue
            return PHAsset.fetchAssets(with: options(NSPredicate(format: "(mediaSubtypes & %lu) != 0", screenshot)))
        case .album(let id): return collection(id).map { PHAsset.fetchAssets(in: $0, options: options()) }
        }
    }

    static func exists(_ album: PhotoAlbum.ID) -> Bool {
        if case .album(let id) = album { collection(id) != nil } else { true }
    }

    private static func collection(_ id: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    @concurrent
    static func all() async -> [PhotoAlbum] {
        let builtIn: [(PhotoAlbum.ID, String)] = [(.all, "All Photos"), (.favorites, "Favorites"), (.videos, "Videos"), (.screenshots, "Screenshots")]
        var users: [PhotoAlbum] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { collection, _, _ in
            users.append(PhotoAlbum(id: .album(collection.localIdentifier), title: collection.localizedTitle ?? "Untitled Album",
                                    count: PHAsset.fetchAssets(in: collection, options: options()).count,
                                    isShared: collection.assetCollectionSubtype == .albumCloudShared))
        }
        return builtIn.map { PhotoAlbum(id: $0.0, title: $0.1, count: assets(of: $0.0)?.count ?? 0) }
            + users.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// Keeps the album on screen up to date. PhotoKit calls it on a thread of its own.
private final class PhotoKitObserver: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private struct State: Sendable {
        var album: PhotoAlbum.ID?
        var list: PhotoKitList?
        var changes = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    @MainActor var changed: (() -> Void)?

    func photoLibraryDidChange(_ change: PHChange) {
        state.withLock { state in
            state.changes += 1
            if let list = state.list, let details = change.changeDetails(for: list.result) {
                state.list = PhotoKitList(result: details.fetchResultAfterChanges)
            }
        }
        Task { @MainActor in changed?() }
    }

    @concurrent
    func list(of album: PhotoAlbum.ID) async -> PhotoKitList? {
        guard PhotoKitAlbums.exists(album) else { return nil }
        let (known, changes) = state.withLock { ($0.album == album ? $0.list : nil, $0.changes) }
        if let known { return known }
        guard let result = PhotoKitAlbums.assets(of: album) else { return nil }
        let list = PhotoKitList(result: result)
        state.withLock { state in
            // After a change during the reading, it may lack that change and could not be kept up to date.
            // The change leads to another reading.
            (state.album, state.list) = state.changes == changes ? (album, list) : (nil, nil)
        }
        return list
    }
}

// MARK: - Requests

/// The requests whose answers come on other threads. All of them may download from iCloud.
private enum PhotoKitRequests {
    static func picture(_ asset: PHAsset, pixels: Int?, progress: @escaping PhotoProgress) async throws(PhotoError) -> CGImage {
        try await PhotoAnswer<CGImage>().value { answer in
            let options = PHImageRequestOptions(), report = answer.reporting(progress)
            options.deliveryMode = .highQualityFormat // one answer only
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            options.progressHandler = { value, _, _, _ in report(value) }
            let size = pixels.map { CGSize(width: $0, height: $0) } ?? PHImageManagerMaximumSize
            let id = PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, info in
                answer.finish(image?.cgImage(forProposedRect: nil, context: nil, hints: nil), info)
            }
            return { PHImageManager.default().cancelImageRequest(id) }
        }
    }

    static func movie(_ asset: PHAsset, progress: @escaping PhotoProgress) async throws(PhotoError) -> PhotoMovie {
        try await PhotoAnswer<PhotoMovie>().value { answer in
            let options = PHVideoRequestOptions(), report = answer.reporting(progress)
            options.isNetworkAccessAllowed = true
            options.progressHandler = { value, _, _, _ in report(value) }
            let id = PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { movie, audioMix, info in
                answer.finish(movie.map { PhotoMovie(asset: $0, audioMix: audioMix) }, info)
            }
            return { PHImageManager.default().cancelImageRequest(id) }
        }
    }

    /// Copies one of the asset's files.
    static func write(_ asset: PHAsset, to file: URL, progress: @escaping PhotoProgress,
                      choose: @Sendable ([PhotoResource]) -> Int?) async throws(PhotoError) {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let index = choose(resources.map(PhotoResource.init)) else { throw .failed(nil) }
        let resource = resources[index], writer: PhotoFileWriter
        do { writer = try PhotoFileWriter(file) } catch { throw PhotoError(error as NSError, photosDomain: PHPhotosErrorDomain) }
        do throws(PhotoError) {
            defer { writer.close() }
            try await PhotoAnswer<Bool>().value { answer in
                let options = PHAssetResourceRequestOptions()
                options.isNetworkAccessAllowed = true
                options.progressHandler = answer.reporting(progress)
                let id = PHAssetResourceManager.default().requestData(for: resource, options: options) { data in
                    do { try writer.write(data) } catch { answer.fail(error) }
                } completionHandler: { error in
                    if let error { answer.fail(error) } else { answer.finish(.success(true)) }
                }
                return { PHAssetResourceManager.default().cancelDataRequest(id) }
            }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}

private extension PhotoAnswer {
    /// PhotoKit gives either a value or a reason in `info`.
    func finish(_ value: Value?, _ info: [AnyHashable: Any]?) {
        if let value { return finish(.success(value)) }
        if let error = info?[PHImageErrorKey] as? NSError { return fail(error) }
        finish(.failure(info?[PHImageResultIsInCloudKey] as? Bool == true ? .offline : .failed(nil)))
    }

    func fail(_ error: any Error) { finish(.failure(PhotoError(error as NSError, photosDomain: PHPhotosErrorDomain))) }
}

private extension PhotoResource {
    init(_ resource: PHAssetResource) {
        let kind: Kind = switch resource.type {
        case .photo: .photo
        case .fullSizePhoto: .editedPhoto
        case .video: .video
        case .fullSizeVideo: .editedVideo
        case .pairedVideo: .motion
        case .fullSizePairedVideo: .editedMotion
        default: .other
        }
        self.init(kind: kind, name: resource.originalFilename, type: resource.uniformTypeIdentifier)
    }
}
