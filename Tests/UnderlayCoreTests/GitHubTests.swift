import Foundation
import Testing
@testable import UnderlayCore

private func pull(_ id: String, _ updated: String, draft: Bool = false, review: String = "null", checks: String? = nil) -> String {
    let rollup = checks.map { #"{"state":"\#($0)"}"# } ?? "null"
    return #"{"id":"\#(id)","number":7,"title":"\#(id)","url":"https://github.com/a/b/pull/7","updatedAt":"\#(updated)","isDraft":\#(draft),"reviewDecision":\#(review),"repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"statusCheckRollup":\#(rollup)}}]}}"#
}

private func issue(_ id: String, _ updated: String) -> String {
    #"{"id":"\#(id)","number":3,"title":"\#(id)","url":"https://github.com/a/b/issues/3","updatedAt":"\#(updated)","repository":{"nameWithOwner":"a/b"}}"#
}

private func repository(_ name: String, _ checks: String?, _ date: String = "2026-12-01T10:00:00Z") -> String {
    let rollup = checks.map { #"{"state":"\#($0)"}"# } ?? "null"
    return #"{"nameWithOwner":"\#(name)","defaultBranchRef":{"name":"main","target":{"url":"https://github.com/\#(name)/commit/1","messageHeadline":"Fix","committedDate":"\#(date)","statusCheckRollup":\#(rollup)}}}"#
}

private func answer(reviews: [String] = [], mine: [String] = [], assigned: [String] = [], opened: [String] = [], repositories: [String] = [], errors: String = "") -> Data {
    func found(_ nodes: [String], more: Int = 0) -> String { #"{"issueCount":\#(nodes.count + more),"nodes":[\#(nodes.joined(separator: ","))]}"# }
    return Data(#"{"data":{"viewer":{"login":"ann","repositories":{"nodes":[\#(repositories.joined(separator: ","))]}},"reviews":\#(found(reviews)),"mine":\#(found(mine)),"assigned":\#(found(assigned)),"opened":\#(found(opened))}\#(errors)}"#.utf8)
}

@Suite struct GitHubAnswerTests {
    @Test func readsPullRequestsWithTheirChecksAndReviews() throws {
        let overview = try GitHubOverview(answer: answer(
            reviews: [pull("r", "2026-12-02T10:00:00Z")],
            mine: [pull("a", "2026-12-02T10:00:00Z", review: "\"APPROVED\"", checks: "SUCCESS"),
                   pull("b", "2026-12-03T10:00:00Z", draft: true, checks: "PENDING"),
                   pull("c", "2026-12-01T10:00:00Z", review: "\"CHANGES_REQUESTED\"", checks: "ERROR"),
                   pull("d", "2026-11-01T10:00:00Z", review: "\"REVIEW_REQUIRED\"", checks: "NEW_WORD")]))
        #expect(overview.login == "ann")
        #expect(overview.reviews.map(\.id) == ["r"])
        #expect(overview.pulls.map(\.id) == ["b", "a", "c", "d"])
        #expect(overview.pulls.map(\.checks) == [.running, .passed, .failed, nil])
        #expect(overview.pulls.map(\.review) == [nil, .approved, .changesRequested, nil])
        #expect(overview.pulls.map(\.isDraft) == [true, false, false, false])
        #expect(overview.pulls[0].reference == "a/b #7")
        #expect(overview.pulls[0].url.absoluteString == "https://github.com/a/b/pull/7")
    }

    @Test func anIssueThatIsBothMineAndAssignedIsThereOnce() throws {
        let both = issue("both", "2026-12-02T10:00:00Z")
        let overview = try GitHubOverview(answer: answer(assigned: [both, issue("x", "2026-12-01T10:00:00Z")], opened: [issue("y", "2026-12-03T10:00:00Z"), both]))
        #expect(overview.issues.map(\.id) == ["y", "both", "x"])
    }

    @Test func buildsNeedChecksAndFailedOnesComeFirst() throws {
        let overview = try GitHubOverview(answer: answer(repositories: [
            repository("a/none", nil), repository("a/good", "SUCCESS", "2026-12-05T10:00:00Z"), repository("a/bad", "FAILURE"),
            repository("a/busy", "EXPECTED", "2026-12-06T10:00:00Z"), #"{"nameWithOwner":"a/empty","defaultBranchRef":null}"#]))
        #expect(overview.builds.map(\.repository) == ["a/bad", "a/busy", "a/good"])
        #expect(overview.builds.map(\.checks) == [.failed, .running, .passed])
        #expect(overview.builds[0].url.absoluteString == "https://github.com/a/bad/commit/1/checks")
        #expect(overview.builds[0].branch == "main")
    }

    /// GitHub leaves out what an organization hides, with a null in its place.
    @Test func nullsAndLinksToOtherPlacesAreLeftOut() throws {
        let elsewhere = issue("z", "2026-12-02T10:00:00Z").replacingOccurrences(of: "https://github.com", with: "file:///etc")
        let overview = try GitHubOverview(answer: answer(mine: ["null", pull("a", "2026-12-02T10:00:00Z")], assigned: [elsewhere, "{}"]))
        #expect(overview.pulls.map(\.id) == ["a"])
        #expect(overview.issues.isEmpty)
    }
}

@Suite struct GitHubClientTests {
    private func load(_ status: Int32, _ output: Data = Data(), _ errors: String = "") async -> Result<GitHubOverview, GitHubProblem> {
        let client = GitHubClient { arguments in
            #expect(arguments.prefix(2) == ["api", "graphql"])
            return CommandResult(status: status, output: output, errors: errors)
        }
        do throws(GitHubProblem) { return .success(try await client.overview()) } catch { return .failure(error) }
    }

    private func problem(_ result: Result<GitHubOverview, GitHubProblem>) -> GitHubProblem? {
        if case .failure(let problem) = result { problem } else { nil }
    }

    @Test func aPartialAnswerIsBetterThanNone() async throws {
        // gh ends with 1 if GitHub reported any error, also next to an answer.
        let result = await load(1, answer(mine: [pull("a", "2026-12-02T10:00:00Z")], errors: #","errors":[{"message":"SAML"}]"#), "gh: SAML")
        #expect(try result.get().pulls.count == 1)
    }

    @Test func saysWhatIsWrong() async {
        #expect(problem(await load(4, Data(), "To get started with GitHub CLI, please run:  gh auth login")) == .signedOut)
        #expect(problem(await load(1, Data(#"{"message":"Bad credentials"}"#.utf8), "gh: Bad credentials (HTTP 401)")) == .signedOut)
        #expect(problem(await load(1, Data(), "error connecting to api.github.com\ncheck your internet connection")) == .failed("error connecting to api.github.com"))
        #expect(problem(await load(0, Data("nonsense".utf8))) == .failed("GitHub’s answer couldn’t be read."))
    }

    @Test func withoutTheToolItSaysSo() async {
        let client = GitHubClient { _ in throw CocoaError(.fileNoSuchFile) }
        await #expect(throws: GitHubProblem.noTool) { try await client.overview() }
    }
}

@MainActor @Suite struct GitHubModelTests {
    @MainActor final class Box {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var loads = 0
        var problem: GitHubProblem?
    }

    let box = Box()

    private func makeModel() -> GitHubModel {
        GitHubModel(now: { [box] in box.now }) { [box] () async throws(GitHubProblem) in
            let problem = await MainActor.run {
                box.loads += 1
                return box.problem
            }
            if let problem { throw problem }
            return GitHubOverview(login: "ann")
        }
    }

    @Test func asksAgainOnlyAfterTwoMinutes() async {
        let model = makeModel()
        await model.refresh()
        await model.refresh()
        #expect(box.loads == 1)
        box.now += 119
        await model.refresh()
        #expect(box.loads == 1)
        box.now += 2
        await model.refresh()
        #expect(box.loads == 2)
        await model.refresh(always: true)
        #expect(box.loads == 3)
    }

    @Test func afterAFailureItAsksAgainSoon() async {
        let model = makeModel()
        box.problem = .failed("offline")
        await model.refresh()
        #expect(box.loads == 1)
        box.now += 14
        await model.refresh()
        #expect(box.loads == 1)
        box.now += 2
        box.problem = nil
        await model.refresh()
        #expect(box.loads == 2 && model.problem == nil && model.overview != nil)
    }

    @Test func aFailureKeepsTheLastAnswerButASignOutDoesNot() async {
        let model = makeModel()
        await model.refresh()
        box.problem = .failed("offline")
        await model.refresh(always: true)
        #expect(model.overview != nil)
        #expect(model.problem == .failed("offline"))
        box.problem = .signedOut
        await model.refresh(always: true)
        #expect(model.overview == nil)
        #expect(model.problem == .signedOut)
        box.problem = nil
        await model.refresh(always: true)
        #expect(model.overview != nil)
        #expect(model.problem == nil)
    }
}

@Suite struct CommandRunnerTests {
    private let shell = URL(filePath: "/bin/sh")

    @Test func givesBothOutputsAndTheStatus() async throws {
        let result = try await runCommand(shell, ["-c", "echo out; echo err >&2; exit 3"])
        #expect(result == CommandResult(status: 3, output: Data("out\n".utf8), errors: "err\n"))
    }

    @Test func aLongAnswerDoesNotBlock() async throws {
        let result = try await runCommand(shell, ["-c", "head -c 3000000 /dev/zero; head -c 300000 /dev/zero >&2"])
        #expect(result.output.count == 3_000_000)
    }

    @Test func whatTakesTooLongIsEnded() async throws {
        let start = Date()
        await #expect(throws: CommandTimeout.self) { try await runCommand(shell, ["-c", "exec sleep 20"], limit: .milliseconds(200)) }
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func addsToTheEnvironment() async throws {
        let result = try await runCommand(shell, ["-c", "printf %s \"$UNDERLAY_TEST\""], environment: ["UNDERLAY_TEST": "yes"])
        #expect(String(decoding: result.output, as: UTF8.self) == "yes")
    }

    @Test func aMissingToolThrows() async {
        await #expect(throws: (any Error).self) { try await runCommand(URL(filePath: "/nowhere/tool"), []) }
    }
}
