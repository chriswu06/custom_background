import Foundation
import Testing
@testable import UnderlayCore

/// Wednesday Dec 9 2026, noon in New York.
@MainActor @Suite struct ScreenTimeTests {
    @MainActor final class Box { var now = nycDate(2026, 12, 9, 12, 0) }

    let box = Box()
    let file = FileManager.default.temporaryDirectory.appending(path: "screen-\(UUID().uuidString)/screen-time.json")
    let mail = UsedApp(id: "com.example.mail", name: "Mail"), maps = UsedApp(id: "com.example.maps", name: "Maps")

    private func makeModel(started: Bool = true) -> ScreenTimeModel {
        let model = ScreenTimeModel(file: file, calendar: { .nyc }, now: { [box] in box.now })
        if started { model.start() }
        return model
    }

    /// Uses `app` for this long, with a look every 15 seconds.
    private func use(_ app: UsedApp?, _ seconds: Int, _ model: ScreenTimeModel) {
        model.sample(app)
        for _ in 0..<(seconds / 15) {
            box.now += 15
            model.sample(app)
        }
    }

    @Test func addsUpTheTimePerApp() {
        let model = makeModel()
        use(mail, 300, model)
        use(maps, 600, model)
        use(mail, 60, model)
        #expect(model.apps.map(\.app) == [maps, mail])
        #expect(model.apps.map(\.seconds) == [600, 360])
        #expect(model.total == 960)
    }

    @Test func nothingIsCountedBeforeTheStart() {
        let model = makeModel(started: false)
        use(mail, 300, model)
        #expect(!model.isOn && model.total == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func timeAwayDoesNotCount() {
        let model = makeModel()
        use(mail, 300, model)
        use(nil, 900, model)
        use(mail, 60, model)
        #expect(model.total == 360)
    }

    /// While the Mac sleeps nobody looks.
    @Test func aLongGapDoesNotCount() {
        let model = makeModel()
        use(mail, 60, model)
        box.now += 3600
        model.sample(mail)
        #expect(model.total == 60)
        box.now -= 7200 // the clock was set back
        model.sample(mail)
        #expect(model.total == 60)
    }

    @Test func shortVisitsAreInTheTotalButNotInTheList() {
        let model = makeModel()
        use(mail, 120, model)
        use(maps, 45, model)
        #expect(model.apps.map(\.app) == [mail])
        #expect(model.total == 165)
    }

    @Test func midnightSplitsTheTime() {
        let model = makeModel()
        box.now = nycDate(2026, 12, 9, 23, 50) + 5
        use(mail, 1200, model)
        #expect(model.total == 605)
        #expect(model.yesterday == 595)
        box.now = nycDate(2026, 12, 11, 9, 0)
        model.sample(mail)
        #expect(model.total == 0)
        #expect(model.yesterday == 605)
    }

    @Test func goesOnAfterARestartAndKeepsTwoDays() throws {
        var model = makeModel()
        use(mail, 300, model)
        model.save()
        model = makeModel(started: false)
        #expect(model.isOn)
        #expect(model.total == 300)
        #expect(model.apps.map(\.app) == [mail])
        box.now = nycDate(2026, 12, 11, 9, 0)
        use(maps, 60, model)
        model.save()
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(!saved.contains("2026-12-09") && !saved.contains("mail"))
    }

    @Test func isSavedAboutOnceAMinute() {
        let model = makeModel()
        use(mail, 75, model)
        #expect(makeModel(started: false).total >= 45)
    }

    @Test func stoppingDeletesEverything() {
        let model = makeModel()
        use(mail, 300, model)
        model.save()
        model.stop()
        #expect(!model.isOn && model.total == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        model.save()
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func readsWell() {
        #expect(ScreenTimeModel.text(59) == "0 min")
        #expect(ScreenTimeModel.text(3599) == "59 min")
        #expect(ScreenTimeModel.text(3600) == "1 h")
        #expect(ScreenTimeModel.text(8100) == "2 h 15 min")
    }
}
