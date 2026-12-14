import Foundation

extension GitHubOverview {
    /// Made up.
    public static var demo: GitHubOverview {
        func item(_ number: Int, _ title: String, _ repository: String, hours: Double, draft: Bool = false, review: GitHubReview? = nil, checks: GitHubChecks? = nil) -> GitHubItem {
            GitHubItem(id: "\(repository)\(number)", number: number, title: title, url: URL(string: "https://github.com/demo/\(number)")!, repository: repository,
                       updated: .now - hours * 3600, isDraft: draft, review: review, checks: checks)
        }
        func build(_ repository: String, _ commit: String, hours: Double, _ checks: GitHubChecks) -> GitHubBuild {
            GitHubBuild(repository: repository, branch: "main", commit: commit, url: URL(string: "https://github.com/demo")!, date: .now - hours * 3600, checks: checks)
        }
        var overview = GitHubOverview(login: "demo")
        overview.reviews = [item(212, "Cache the tide tables for a day", "harbor/tides", hours: 1, checks: .passed)]
        overview.pulls = [item(48, "Show the ferry's next three departures", "demo/ferry-board", hours: 0.4, checks: .running),
                          item(45, "Drop support for the old timetable format", "demo/ferry-board", hours: 20, review: .changesRequested, checks: .failed),
                          item(9, "Print the route on one page", "demo/harbor-walks", hours: 52, review: .approved, checks: .passed),
                          item(7, "Try another map projection", "demo/harbor-walks", hours: 300, draft: true)]
        overview.builds = [build("demo/ferry-board", "Read the timetable in UTC", hours: 3, .failed), build("demo/harbor-walks", "Fix a typo on the east pier", hours: 26, .passed)]
        overview.issues = [item(44, "The board is blank after midnight", "demo/ferry-board", hours: 5), item(208, "Spring tides are an hour off", "harbor/tides", hours: 80)]
        return overview
    }
}
