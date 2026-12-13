import CoreGraphics
import Testing
@testable import UnderlayCore

@Suite struct PhotosZoomTests {
    @Test func aPhotoFitsByItsTighterSide() {
        #expect(PhotoZoom.fit(width: 4000, height: 2000, in: CGSize(width: 800, height: 800)) == CGSize(width: 800, height: 400))
        #expect(PhotoZoom.fit(width: 1000, height: 2000, in: CGSize(width: 800, height: 800)) == CGSize(width: 400, height: 800))
        #expect(PhotoZoom.fit(width: 0, height: 0, in: CGSize(width: 800, height: 800)) == .zero)
    }

    @Test func aDoubleClickShowsThePixelsAndGoesBack() {
        let fit = CGSize(width: 800, height: 400)
        let actual = PhotoZoom.actualSize(width: 4000, fit: fit, screenScale: 2)
        #expect(actual == 2.5)
        #expect(PhotoZoom.toggled(1, actualSize: actual) == 2.5)
        #expect(PhotoZoom.toggled(2.5, actualSize: actual) == 1)
        #expect(PhotoZoom.toggled(1, actualSize: 0.3) == 2)
    }

    @Test func stepsStayBetweenFitAndLimit() {
        #expect(PhotoZoom.stepped(1, larger: false, limit: 4) == 1)
        #expect(PhotoZoom.stepped(1, larger: true, limit: 4) == 1.5)
        #expect(PhotoZoom.stepped(3.5, larger: true, limit: 4) == 4)
        #expect(PhotoZoom.limit(actualSize: 0.2) == 4)
        #expect(PhotoZoom.limit(actualSize: 2.5) == 7.5)
    }
}
