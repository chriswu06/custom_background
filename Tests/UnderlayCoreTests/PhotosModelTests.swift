import AVFoundation
import Foundation
import Testing
@testable import UnderlayCore

/// Made-up photos whose large pictures come only when the test says so, with a record of what was asked.
@MainActor
final class FakePhotos: PhotoSource {
    let demo: DemoPhotos
    var log: [String] = []
    var pictures: [(id: String, pixels: Int?, done: CheckedContinuation<Result<CGImage, PhotoError>, Never>, progress: PhotoProgress)] = []
    var deliverThumbnail: [String: @MainActor (CGImage) -> Void] = [:]
    var cancelledThumbnails: [String] = []
    var writeError: PhotoError?
    var listReads = 0
    var isStopped = false

    init(count: Int = 40, access: PhotoAccess = .all, files: PhotoFiles) { demo = DemoPhotos(count: count, access: access, files: files) }

    var access: PhotoAccess { demo.access }
    var onChange: (() -> Void)? { get { demo.onChange } set { demo.onChange = newValue } }
    func requestAccess() async { log.append("ask"); await demo.requestAccess() }
    func albums() async -> [PhotoAlbum] { log.append("albums"); return await demo.albums() }
    func list(of album: PhotoAlbum.ID) async -> (any PhotoList)? { listReads += 1; log.append("list"); return await demo.list(of: album) }

    func thumbnail(of item: PhotoItem, pixels: Int, shape: PhotoShape, deliver: @escaping @MainActor (CGImage) -> Void) -> PhotoRequest {
        deliverThumbnail[item.id] = deliver
        return PhotoRequest { self.cancelledThumbnails.append(item.id) }
    }

    func prepare(_ soon: [PhotoItem], forget: [PhotoItem], pixels: Int) {}

    func picture(of item: PhotoItem, pixels: Int?, progress: @escaping PhotoProgress) async throws(PhotoError) -> CGImage {
        try await withCheckedContinuation { pictures.append((item.id, pixels, $0, progress)) }.get()
    }

    func movie(of item: PhotoItem, progress: @escaping PhotoProgress) async throws(PhotoError) -> PhotoMovie {
        log.append("movie \(item.id)")
        return try await demo.movie(of: item, progress: progress)
    }

    func writeMotion(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        try await demo.writeMotion(of: item, to: file, progress: progress)
    }

    func writeFile(of item: PhotoItem, to file: URL, progress: @escaping PhotoProgress) async throws(PhotoError) {
        if let writeError { throw writeError }
        progress(0.4)
        do { try Data(item.id.utf8).write(to: file) } catch { throw .diskFull }
    }

    func fileInfo(of item: PhotoItem) -> PhotoFileInfo { demo.fileInfo(of: item) }
    func stop() { isStopped = true; demo.stop() }
}

/// `eventually` with more patience: making a video can take a while on a busy Mac.
@MainActor
func eventuallyWithPhotos(_ what: Comment = "condition", _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<6000 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("never happened: \(what)", sourceLocation: sourceLocation)
}

private func image(_ side: Int) -> CGImage {
    CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

@MainActor
@Suite final class PhotosModelTests {
    final class Outside {
        var log: [String] = []
        var copied: URL?
        var showError: (any Error)?
    }

    struct Refusal: LocalizedError { var errorDescription: String? { "Not allowed." } }

    let outside = Outside()
    let files = PhotoFiles()
    let defaults: UserDefaults

    init() throws {
        // In the same folder, so that they go away with it.
        defaults = UserDefaults(suiteName: try files.place(for: "settings").path)!
    }

    deinit { files.removeAll() }

    func photos(access: PhotoAccess = .all) -> FakePhotos {
        FakePhotos(access: access, files: PhotoFiles(folder: files.folder.appending(path: "videos")))
    }

    func make(_ given: FakePhotos? = nil) -> (PhotosModel, FakePhotos) {
        let outside = outside, source = given ?? photos()
        let model = PhotosModel(source: source, outside: PhotosOutside(
            openPhotos: { outside.log.append("open") },
            showInPhotos: { outside.log.append("show \($0)"); if let error = outside.showError { throw error } },
            openPrivacySettings: { outside.log.append("settings") },
            copy: { outside.copied = $0; return "Copied" }, leave: { outside.log.append("leave") }), files: PhotoFiles(folder: files.folder.appending(path: "copies")), defaults: defaults, calendar: { .nyc })
        return (model, source)
    }

    func shown() async -> (PhotosModel, FakePhotos) {
        let (model, source) = make()
        model.didShow()
        await eventuallyWithPhotos("the photos are read") { model.grid != nil && !model.albums.isEmpty }
        return (model, source)
    }

    // MARK: Access

    @Test func nothingIsReadOrAskedBeforeTheUserSaysSo() async {
        let (model, source) = make(photos(access: .notAsked))
        model.didShow()
        await Task.yield()
        #expect(source.log.isEmpty)
        #expect(model.access == .notAsked)
        await model.askForAccess()
        #expect(source.log.first == "ask")
        await eventuallyWithPhotos { model.grid != nil }
        #expect(model.access == .all)
    }

    @Test func aRefusalReadsNothingAndIsNotAskedAgain() async {
        let source = photos(access: .notAsked)
        source.demo.answer = .refused
        let (model, _) = make(source)
        await model.askForAccess()
        await model.askForAccess()
        #expect(source.log == ["ask"])
        #expect(model.access == .refused)
        model.openPrivacySettings()
        #expect(outside.log == ["settings", "leave"])
    }

    @Test func accessGivenInSystemSettingsCountsWhenThePanelIsShown() async {
        let (model, source) = make(photos(access: .refused))
        model.didShow()
        source.demo.access = .some
        model.didShow()
        await eventuallyWithPhotos { model.grid != nil }
        #expect(model.access == .some)
        source.demo.access = .refused
        model.didShow()
        #expect(model.grid == nil)
        #expect(model.albums.isEmpty)
    }

    // MARK: Albums

    @Test func anAlbumShowsOnlyItsPhotos() async {
        let (model, _) = await shown()
        #expect(model.grid?.list.count == 40)
        model.select(.videos)
        #expect(model.grid == nil)
        await eventuallyWithPhotos { model.grid != nil }
        let list = model.grid!.list
        #expect(list.count == model.albums.first { $0.id == .videos }?.count)
        #expect((0..<list.count).allSatisfy { list.item(at: $0).isVideo })
    }

    @Test func aDeletedAlbumGivesWayToAllPhotos() async {
        let (model, _) = await shown()
        model.select(.album("Gone"))
        await eventuallyWithPhotos { model.grid != nil }
        #expect(model.albumID == .all)
        #expect(model.grid?.list.count == 40)
    }

    @Test func comingBackReadsNothingAgain() async {
        let (model, source) = await shown()
        let reads = source.listReads
        model.didHide()
        model.didShow()
        await Task.yield()
        #expect(source.listReads == reads)
    }

    // MARK: Changes

    @Test func newPhotosShowUpByThemselves() async {
        let (model, source) = await shown()
        source.demo.add(3)
        await eventuallyWithPhotos { model.grid?.list.count == 43 }
        await eventuallyWithPhotos { model.albums.first?.count == 43 }
        #expect(model.grid?.days.last?.range.upperBound == 43)
    }

    @Test func theSelectionFollowsItsPhoto() async {
        let (model, source) = await shown()
        model.open(10)
        model.closeViewer()
        #expect(model.selectedIndex == 10)
        source.demo.remove(["demo-2"])
        await eventuallyWithPhotos { model.grid?.list.count == 39 }
        #expect(model.selection?.id == "demo-10")
        #expect(model.selectedIndex == 9)
        source.demo.remove(["demo-10"])
        await eventuallyWithPhotos { model.grid?.list.count == 38 }
        #expect(model.selection == nil)
    }

    @Test func theOpenPhotoStaysOpenWhenOthersChange() async {
        let (model, source) = await shown()
        model.open(10)
        source.demo.remove(["demo-2"])
        await eventuallyWithPhotos { model.viewer.count == 39 }
        #expect(model.viewer.item?.id == "demo-10")
        #expect(model.viewer.index == 9)
        source.demo.remove(["demo-10"])
        await eventuallyWithPhotos { model.viewer.item?.id == "demo-11" }
        source.demo.remove(Set((0..<40).map { "demo-\($0)" }))
        await eventuallyWithPhotos { !model.viewer.isOpen }
        source.finishAll()
    }

    // MARK: Keys

    @Test func theFirstArrowSelectsWhatIsInView() async {
        let (model, _) = await shown()
        model.layout = PhotoGridLayout(sections: model.sections, width: 400, size: 90)
        model.visibleItems = 20..<30
        model.moveSelection(byRows: -1)
        #expect(model.selectedIndex == 29)
        model.moveSelection(byRows: -1)
        #expect(model.selectedIndex == model.layout!.item(29, movedByRows: -1))
    }

    @Test func returnOpensTheSelectedPhoto() async {
        let (model, source) = await shown()
        #expect(!model.openSelection())
        model.layout = PhotoGridLayout(sections: model.sections, width: 400, size: 90)
        model.moveSelection(byRows: 1)
        #expect(model.openSelection())
        #expect(model.viewer.item == model.selection)
        source.finishAll()
    }

    @Test func closingSelectsTheLastPhotoShown() async {
        let (model, source) = await shown()
        model.open(10)
        model.step(1)
        model.closeViewer()
        #expect(model.selectedIndex == 11)
        #expect(!model.viewer.isOpen)
        source.finishAll()
    }

    // MARK: Kept for next time

    @Test func sizeAndAlbumListAreRemembered() {
        let (model, _) = make()
        #expect(model.showsAlbums)
        model.size = 200
        model.showsAlbums = false
        let (again, _) = make()
        #expect(again.size == 200)
        #expect(!again.showsAlbums)
        defaults.set(9999.0, forKey: "photos.thumbnailSize")
        #expect(make().0.size == PhotoGridLayout.sizes.upperBound)
    }

    @Test func smallSquaresAreGroupedByMonth() async {
        let (model, _) = await shown()
        model.size = 120
        #expect(model.sections == model.grid?.days)
        model.size = 60
        #expect(model.sections == model.grid?.months)
    }

    // MARK: Other apps

    @Test func copyingPutsAFileOnTheClipboardUntilTheEnd() async throws {
        let (model, source) = await shown()
        #expect(!model.copy(nil))
        model.open(3)
        #expect(model.copy(nil))
        await eventuallyWithPhotos { outside.copied != nil }
        let file = try #require(outside.copied)
        #expect(file.lastPathComponent == "IMG_1003.mov")
        #expect(try String(contentsOf: file, encoding: .utf8) == "demo-3")
        model.shutDown()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(source.isStopped)
        source.finishAll()
    }

    @Test func nothingIsCopiedAfterTheEnd() async {
        let (model, _) = await shown()
        model.copy(model.grid?.list.item(at: 0))
        model.shutDown()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(outside.copied == nil)
        #expect(!FileManager.default.fileExists(atPath: files.folder.appending(path: "copies").path))
    }

    @Test func aFailedCopySaysWhy() async {
        let (model, source) = await shown()
        source.writeError = .offline
        model.copy(model.grid?.list.item(at: 0))
        await eventuallyWithPhotos { model.problem != nil }
        #expect(model.problem == PhotoError.offline.message)
        #expect(model.activity == nil)
        #expect(outside.copied == nil)
        model.dismissProblem()
        #expect(model.problem == nil)
    }

    @Test func photosOpensBeforeFrontIsLeftAndThenShowsTheItem() async {
        let (model, _) = await shown()
        outside.showError = Refusal()
        model.showInPhotos(model.grid!.list.item(at: 2))
        await eventuallyWithPhotos { model.problem != nil }
        #expect(outside.log == ["open", "leave", "show demo-2"])
        #expect(model.problem == "Not allowed.")
    }
}

extension FakePhotos {
    /// Lets every waiting task end.
    func finishAll() {
        pictures.forEach { $0.done.resume(returning: .failure(.missing)) }
        pictures = []
    }

    func finish(_ result: Result<CGImage, PhotoError>) { pictures.removeFirst().done.resume(returning: result) }
}

@MainActor
@Suite final class PhotoViewerTests {
    let source: FakePhotos
    let files = PhotoFiles()
    let viewer: PhotoViewer
    let list: any PhotoList

    init() async {
        source = FakePhotos(files: files)
        viewer = PhotoViewer(source: source, files: files)
        list = await source.demo.list(of: .all)!
    }

    deinit { files.removeAll() }

    @Test func theRoughPictureComesFirstAndNeverReplacesTheRealOne() async {
        viewer.open(0, in: list)
        source.deliverThumbnail["demo-0"]?(image(5))
        #expect(viewer.picture?.width == 5)
        #expect(viewer.isRough)
        await eventuallyWithPhotos { !source.pictures.isEmpty }
        source.finish(.success(image(50)))
        await eventuallyWithPhotos { viewer.picture?.width == 50 }
        #expect(!viewer.isRough)
        source.deliverThumbnail["demo-0"]?(image(6))
        #expect(viewer.picture?.width == 50)
    }

    @Test func whatComesTooLateIsIgnored() async {
        viewer.open(0, in: list)
        await eventuallyWithPhotos { source.pictures.count == 1 }
        let rough = source.deliverThumbnail["demo-0"]
        viewer.step(1)
        #expect(source.cancelledThumbnails == ["demo-0"])
        rough?(image(5))
        source.pictures[0].progress(0.5)
        await eventuallyWithPhotos { source.pictures.count == 2 }
        source.finish(.success(image(50)))
        source.finish(.success(image(60)))
        await eventuallyWithPhotos { viewer.picture != nil }
        #expect(viewer.picture?.width == 60)
        #expect(viewer.progress == nil)
    }

    @Test func thereIsNothingBeyondTheEnds() {
        viewer.open(0, in: list)
        #expect(!viewer.hasPrevious)
        viewer.step(-1)
        #expect(viewer.index == 0)
        viewer.open(39, in: list)
        #expect(viewer.hasPrevious && !viewer.hasNext)
        viewer.step(1)
        #expect(viewer.index == 39)
        viewer.close()
        viewer.step(-1)
        #expect(!viewer.isOpen)
    }

    @Test func aDownloadShowsItsProgressAndCanBeTriedAgain() async {
        viewer.open(0, in: list)
        await eventuallyWithPhotos { !source.pictures.isEmpty }
        source.pictures[0].progress(0.3)
        #expect(viewer.progress == 0.3)
        source.finish(.failure(.offline))
        await eventuallyWithPhotos { viewer.problem != nil }
        #expect(viewer.problem == PhotoError.offline.message)
        viewer.retry()
        #expect(viewer.problem == nil)
        await eventuallyWithPhotos { !source.pictures.isEmpty }
        source.finish(.success(image(50)))
        await eventuallyWithPhotos { viewer.picture != nil }
        #expect(viewer.progress == nil)
    }

    @Test func theWholeSizeIsLoadedOnceAndOnlyIfNeeded() async {
        viewer.spacePixels = 1000
        viewer.open(0, in: list)
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(source.pictures[0].pixels == 1000)
        source.finish(.success(image(50)))
        await eventuallyWithPhotos { viewer.picture != nil }
        viewer.needWholeSize()
        viewer.needWholeSize()
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(source.pictures[0].pixels == nil)
        #expect(viewer.picture?.width == 50)
        source.finish(.success(image(80)))
        await eventuallyWithPhotos { viewer.picture?.width == 80 }
        viewer.spacePixels = 3000
        await Task.yield()
        #expect(source.pictures.isEmpty)
    }

    @Test func aLargerWindowLoadsALargerPicture() async {
        viewer.spacePixels = 1000
        viewer.open(0, in: list)
        await eventuallyWithPhotos { source.pictures.count == 1 }
        source.finish(.success(image(50)))
        viewer.spacePixels = 2000
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(source.pictures[0].pixels == 2000)
        source.finishAll()
    }

    @Test func anEditedPhotoIsLoadedAgainButAFavoriteIsNot() async throws {
        viewer.open(0, in: list)
        await eventuallyWithPhotos { source.pictures.count == 1 }
        source.finish(.success(image(50)))
        await eventuallyWithPhotos { viewer.picture != nil }
        source.demo.toggleFavorite("demo-0")
        viewer.update(try #require(await source.demo.list(of: .all)))
        #expect(viewer.item?.isFavorite == true)
        await Task.yield()
        #expect(source.pictures.isEmpty)
        source.demo.edit("demo-0")
        viewer.update(try #require(await source.demo.list(of: .all)))
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(viewer.picture?.width == 50)
        source.finishAll()
    }

    @Test func aChangeOrAnotherTryKeepsTheWholeSize() async throws {
        viewer.open(0, in: list)
        await eventuallyWithPhotos { source.pictures.count == 1 }
        source.finish(.success(image(50)))
        viewer.needWholeSize()
        await eventuallyWithPhotos { source.pictures.count == 1 }
        source.finish(.failure(.offline))
        await eventuallyWithPhotos { viewer.problem != nil }
        viewer.retry()
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(source.pictures.first.map { $0.pixels == nil } == true)
        source.finish(.success(image(80)))
        await eventuallyWithPhotos { viewer.picture?.width == 80 }
        source.demo.edit("demo-0")
        viewer.update(try #require(await source.demo.list(of: .all)))
        await eventuallyWithPhotos { source.pictures.count == 1 }
        #expect(source.pictures.first.map { $0.pixels == nil } == true)
        source.finishAll()
    }

    // MARK: Videos

    @Test func aVideoPlaysAndStopsWhenAnotherItemIsShown() async throws {
        viewer.open(3, in: list)
        await eventuallyWithPhotos { viewer.player != nil }
        let player = try #require(viewer.player)
        #expect(player.rate == 0)
        viewer.togglePlay()
        #expect(player.rate == 1)
        viewer.togglePlay()
        #expect(player.rate == 0)
        viewer.togglePlay()
        viewer.step(1)
        #expect(player.rate == 0)
        #expect(viewer.player == nil)
        source.finishAll()
    }

    @Test func aVideoStopsWhenThePanelIsHidden() async throws {
        viewer.open(3, in: list)
        await eventuallyWithPhotos { viewer.player != nil }
        viewer.togglePlay()
        viewer.pause()
        #expect(viewer.player?.rate == 0)
        #expect(viewer.isOpen)
    }

    @Test func aLivePhotoMovesWhilePressedAndItsFileGoesAway() async throws {
        viewer.open(6, in: list)
        viewer.playMotion()
        await eventuallyWithPhotos { viewer.motion != nil }
        let file = try #require((viewer.motion?.currentItem?.asset as? AVURLAsset)?.url)
        viewer.endMotion()
        #expect(viewer.motion == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
        viewer.togglePlay()
        #expect(viewer.motion != nil)
        viewer.close()
        #expect(viewer.motion == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        source.finishAll()
    }

    @Test func anEditWhileALivePhotoLoadsIsNoProblem() async throws {
        viewer.open(6, in: list)
        viewer.playMotion()
        await Task.yield()
        source.demo.edit("demo-6")
        viewer.update(try #require(await source.demo.list(of: .all)))
        viewer.playMotion()
        await eventuallyWithPhotos { viewer.motion != nil || viewer.problem != nil }
        #expect(viewer.problem == nil)
        viewer.close()
        source.finishAll()
    }

    @Test func lettingGoBeforeItIsLoadedPlaysNothing() async {
        viewer.open(6, in: list)
        viewer.playMotion()
        viewer.endMotion()
        await eventuallyWithPhotos { viewer.motionIsLoaded }
        #expect(viewer.motion == nil)
        source.finishAll()
    }
}

@MainActor
@Suite final class DemoPhotosTests {
    let files = PhotoFiles()
    deinit { files.removeAll() }

    @Test func theLibraryIsTheSameWhicheverWayItIsRead() async {
        let list = await DemoPhotos(count: 300, files: files).list(of: .all)!
        let dates = list.dates(in: 0..<300).compactMap(\.self)
        #expect(dates == dates.sorted())
        #expect((0..<300).allSatisfy { list.index(of: list.item(at: $0).id) == $0 })
        #expect(list.index(of: "demo-999") == nil)
    }

    @Test func thumbnailsFillASquareAndPicturesKeepTheirShape() async throws {
        let demo = DemoPhotos(count: 20, files: files)
        let item = await demo.list(of: .all)!.item(at: 0)
        var small: CGImage?
        _ = demo.thumbnail(of: item, pixels: 64, shape: .square) { small = $0 }
        await eventuallyWithPhotos { small != nil }
        #expect(small?.width == 64 && small?.height == 64)
        let large = try await demo.picture(of: item, pixels: 400, progress: { _ in })
        #expect(max(large.width, large.height) == 400)
        #expect(abs(Double(large.width) / Double(large.height) - Double(item.width) / Double(item.height)) < 0.02)
    }

    @Test func originalsInICloudNeedTheInternet() async {
        let demo = DemoPhotos(count: 20, files: files)
        demo.isOffline = true
        let list = await demo.list(of: .all)!
        await #expect(throws: PhotoError.offline) { try await demo.picture(of: list.item(at: 4), pixels: 100, progress: { _ in }) }
    }

    @Test func aVideoHasItsLength() async throws {
        let demo = DemoPhotos(count: 20, files: files)
        let movie = try await demo.movie(of: PhotoItem(id: "demo-1", kind: .video(seconds: 3), date: nil, width: 400, height: 300), progress: { _ in })
        #expect(abs(try await movie.asset.load(.duration).seconds - 3) < 0.2)
    }
}
