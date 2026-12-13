import Foundation
import Testing
@testable import UnderlayCore

@Suite struct PhotosTextTests {
    let text = PhotoText(locale: Locale(identifier: "en_US"), calendar: .nyc)
    let noon = Calendar.nyc.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 14, minute: 5))!

    func item(_ kind: PhotoItem.Kind, date: Date? = nil, isFavorite: Bool = false) -> PhotoItem {
        PhotoItem(id: "1", kind: kind, date: date, isFavorite: isFavorite, width: 4, height: 3)
    }

    /// Times are written with a narrow space, which looks like any other here.
    func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

    @Test func titlesNameTheDayAndAnotherYear() {
        let section = PhotoSection(start: 0, count: 1, date: noon)
        #expect(text.title(of: section, byMonth: false, now: noon) == "Saturday, March 7")
        #expect(text.title(of: section, byMonth: false, now: noon.addingTimeInterval(400 * 86_400)) == "Saturday, March 7, 2026")
        #expect(text.title(of: section, byMonth: true, now: noon) == "March 2026")
        #expect(text.title(of: PhotoSection(start: 0, count: 1, date: nil), byMonth: true) == "No Date")
    }

    @Test func voiceOverHearsKindAndDate() {
        #expect(plain(text.spoken(item(.photo, date: noon))) == "Photo, March 7, 2026 at 2:05 PM")
        #expect(plain(text.spoken(item(.livePhoto, date: noon, isFavorite: true))) == "Live Photo, March 7, 2026 at 2:05 PM, favorite")
        #expect(text.spoken(item(.video(seconds: 65))) == "Video, 1 minute, 5 seconds, no date")
        #expect(text.spoken(item(.screenshot)) == "Screenshot, no date")
    }

    @Test func theInfoLineHasDateAndTime() {
        #expect(plain(text.info(item(.photo, date: noon))) == "Saturday, March 7, 2026 at 2:05 PM")
        #expect(text.info(item(.photo)) == "No date")
    }

    @Test(arguments: [(0.2, "0:00"), (7, "0:07"), (59.6, "1:00"), (3723, "1:02:03"), (.nan, "0:00")] as [(Double, String)])
    func lengths(seconds: Double, expected: String) { #expect(PhotoText.length(seconds) == expected) }
}

@Suite struct PhotoErrorTests {
    func error(_ domain: String, _ code: Int, under: NSError? = nil) -> PhotoError {
        PhotoError(NSError(domain: domain, code: code, userInfo: under.map { [NSUnderlyingErrorKey: $0] } ?? [:]), photosDomain: "Kit")
    }

    @Test func aMissingConnectionIsRecognizedWhereverItIs() {
        #expect(error("Kit", 3169) == .offline)
        #expect(error("Kit", 3164) == .offline)
        #expect(error(NSURLErrorDomain, NSURLErrorNotConnectedToInternet) == .offline)
        #expect(error("Kit", -1, under: NSError(domain: "CKErrorDomain", code: 4)) == .offline)
    }

    @Test func otherReasonsAreTold() {
        #expect(error("Kit", 3114) == .libraryAway)
        #expect(error("Kit", 3201) == .missing)
        #expect(error("Other", 3169) != .offline)
        #expect(error(NSCocoaErrorDomain, NSFileWriteOutOfSpaceError) == .diskFull)
        let unknown = PhotoError(NSError(domain: "Kit", code: 1, userInfo: [NSLocalizedDescriptionKey: "Broken."]), photosDomain: "Kit")
        #expect(unknown.message == "Photos couldn’t provide it. Broken.")
    }
}

@Suite struct PhotosFilesTests {
    let heic = PhotoResource(kind: .photo, name: "IMG_0001.HEIC", type: "public.heic")
    let edited = PhotoResource(kind: .editedPhoto, name: "FullSizeRender.jpg", type: "public.jpeg")
    let motion = PhotoResource(kind: .motion, name: "IMG_0001.MOV", type: "com.apple.quicktime-movie")

    @Test func anUneditedPhotoIsItsOriginal() {
        #expect([motion, heic].indexOfFile(forVideo: false) == 1)
        #expect([motion, heic].fileInfo(forVideo: false) == PhotoFileInfo(name: "IMG_0001.HEIC", type: "public.heic"))
    }

    @Test func anEditedPhotoIsTheEditedOneWithTheOriginalsName() {
        #expect([heic, edited].indexOfFile(forVideo: false) == 1)
        #expect([heic, edited].fileInfo(forVideo: false) == PhotoFileInfo(name: "IMG_0001.jpg", type: "public.jpeg"))
    }

    @Test func aVideoIsNeverMixedUpWithAPhoto() {
        let video = PhotoResource(kind: .video, name: "A.MP4", type: "public.mpeg-4")
        #expect([heic, video].indexOfFile(forVideo: true) == 1)
        #expect([heic].indexOfFile(forVideo: true) == nil)
        #expect([PhotoResource]().fileInfo(forVideo: true).name == "Video.mov")
    }

    @Test func theMotionOfAnEditedLivePhotoIsTheEditedOne() {
        let editedMotion = PhotoResource(kind: .editedMotion, name: "FullSizeRender.mov", type: "com.apple.quicktime-movie")
        #expect([heic, motion].indexOfMotion == 1)
        #expect([heic, motion, editedMotion].indexOfMotion == 2)
        #expect([heic].indexOfMotion == nil)
    }

    @Test func copiesAreGoneAfterwards() throws {
        let files = PhotoFiles()
        let a = try files.place(for: "A.jpg"), b = try files.place(for: "A.jpg")
        #expect(a != b)
        try Data([1]).write(to: a)
        try Data([1]).write(to: b)
        files.remove(a)
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(FileManager.default.fileExists(atPath: b.path))
        files.removeAll()
        #expect(!FileManager.default.fileExists(atPath: files.folder.path))
    }

    @Test func thereAreNoNewPlacesAfterTheEnd() {
        let files = PhotoFiles()
        files.removeAll()
        #expect(throws: CancellationError.self) { try files.place(for: "A.jpg") }
        #expect(!FileManager.default.fileExists(atPath: files.folder.path))
    }

    @Test func aNameCanNotLeaveTheFolder() throws {
        let files = PhotoFiles()
        defer { files.removeAll() }
        #expect(try files.place(for: "../../a.jpg").lastPathComponent == "..-..-a.jpg")
    }

    @Test func photosIsAskedToShowTheItemWithThisID() {
        let event = PhotosAppEvents.show("ABC/L0/001", target: .init(bundleIdentifier: PhotosAppEvents.bundleID))
        #expect(event.eventClass == fourCharCode("IPXS"))
        #expect(event.eventID == fourCharCode("spot"))
        let item = event.paramDescriptor(forKeyword: fourCharCode("----"))
        #expect(item?.descriptorType == fourCharCode("obj "))
        #expect(item?.forKeyword(fourCharCode("want"))?.typeCodeValue == fourCharCode("IPmi"))
        #expect(item?.forKeyword(fourCharCode("form"))?.enumCodeValue == fourCharCode("ID  "))
        #expect(item?.forKeyword(fourCharCode("seld"))?.stringValue == "ABC/L0/001")
    }
}
