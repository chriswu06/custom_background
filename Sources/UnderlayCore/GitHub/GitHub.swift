import Foundation

public enum GitHubChecks: Equatable, Sendable {
    case passed, running, failed

    /// GitHub's word for the state of all checks together.
    init?(_ state: String?) {
        switch state {
        case "SUCCESS": self = .passed
        case "PENDING", "EXPECTED": self = .running
        case "FAILURE", "ERROR": self = .failed
        default: return nil
        }
    }
}

public enum GitHubReview: Equatable, Sendable {
    case approved, changesRequested
}

/// A pull request or an issue.
public struct GitHubItem: Equatable, Identifiable, Sendable {
    public let id: String
    public let number: Int
    public let title: String
    public let url: URL
    public let repository: String
    public let updated: Date
    public var isDraft = false
    public var review: GitHubReview?
    public var checks: GitHubChecks?

    public var reference: String { "\(repository) #\(number)" }
}

/// The latest commit on the main branch of a repository.
public struct GitHubBuild: Equatable, Identifiable, Sendable {
    public let repository: String
    public let branch: String
    public let commit: String
    public let url: URL
    public let date: Date
    public let checks: GitHubChecks

    public var id: String { repository }
}

public struct GitHubOverview: Equatable, Sendable {
    public var login: String
    /// Pull requests that wait for the user's review.
    public var reviews: [GitHubItem] = []
    public var pulls: [GitHubItem] = []
    public var builds: [GitHubBuild] = []
    public var issues: [GitHubItem] = []

    public init(login: String) { self.login = login }

    public init(answer: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try decoder.decode(Answer.self, from: answer).data
        login = data.viewer.login
        reviews = Self.sorted(data.reviews.items)
        pulls = Self.sorted(data.mine.items)
        issues = Self.sorted(data.assigned.items + data.opened.items)
        builds = (data.viewer.repositories.nodes ?? []).compactMap(\.value?.build).sorted {
            ($0.checks == .failed ? 0 : 1, $1.date) < ($1.checks == .failed ? 0 : 1, $0.date)
        }
    }

    public var isEmpty: Bool { reviews.isEmpty && pulls.isEmpty && builds.isEmpty && issues.isEmpty }

    /// Newest change first, each once.
    private static func sorted(_ items: [GitHubItem]) -> [GitHubItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }.sorted { $0.updated > $1.updated }
    }

    /// One request for everything the tab shows.
    static let query = """
        query {
          viewer {
            login
            repositories(first: 20, orderBy: {field: PUSHED_AT, direction: DESC}, isArchived: false,
                         affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]) {
              nodes { nameWithOwner defaultBranchRef { name target { ... on Commit { url messageHeadline committedDate statusCheckRollup { state } } } } }
            }
          }
          reviews: search(query: "is:pr is:open archived:false sort:updated-desc review-requested:@me", type: ISSUE, first: 30) { nodes { ...pull } }
          mine: search(query: "is:pr is:open archived:false sort:updated-desc author:@me", type: ISSUE, first: 30) { nodes { ...pull } }
          assigned: search(query: "is:issue is:open archived:false sort:updated-desc assignee:@me", type: ISSUE, first: 30) { nodes { ...issue } }
          opened: search(query: "is:issue is:open archived:false sort:updated-desc author:@me", type: ISSUE, first: 30) { nodes { ...issue } }
        }
        fragment pull on PullRequest {
          id number title url updatedAt isDraft reviewDecision repository { nameWithOwner }
          commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }
        }
        fragment issue on Issue { id number title url updatedAt repository { nameWithOwner } }
        """
}

// MARK: GitHub's answer

private struct Answer: Decodable {
    struct Content: Decodable {
        let viewer: Viewer
        let reviews, mine, assigned, opened: Found
    }

    struct Viewer: Decodable {
        let login: String
        let repositories: Nodes<Repository>
    }

    struct Nodes<Node: Decodable>: Decodable { let nodes: [Lenient<Node>]? }

    /// One entry that can't be read doesn't spoil the others.
    struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    struct Found: Decodable {
        let nodes: [Lenient<Item>]?
        var items: [GitHubItem] { (nodes ?? []).compactMap(\.value?.item) }
    }

    struct Rollup: Decodable { let state: String? }

    struct Item: Decodable {
        struct Owner: Decodable { let nameWithOwner: String }
        struct Commits: Decodable { let nodes: [Node]? }
        struct Node: Decodable { let commit: Commit }
        struct Commit: Decodable { let statusCheckRollup: Rollup? }

        let id: String, number: Int, title: String, url: URL, updatedAt: Date, repository: Owner
        let isDraft: Bool?, reviewDecision: String?, commits: Commits?

        var item: GitHubItem? {
            guard url.isWebPage else { return nil }
            let review: GitHubReview? = switch reviewDecision {
            case "APPROVED": .approved
            case "CHANGES_REQUESTED": .changesRequested
            default: nil
            }
            return GitHubItem(id: id, number: number, title: title, url: url, repository: repository.nameWithOwner, updated: updatedAt,
                              isDraft: isDraft ?? false, review: review, checks: GitHubChecks(commits?.nodes?.last?.commit.statusCheckRollup?.state))
        }
    }

    struct Repository: Decodable {
        struct Branch: Decodable { let name: String, target: Target? }
        struct Target: Decodable { let url: URL, messageHeadline: String, committedDate: Date, statusCheckRollup: Rollup? }

        let nameWithOwner: String
        let defaultBranchRef: Branch?

        var build: GitHubBuild? {
            guard let branch = defaultBranchRef, let target = branch.target, target.url.isWebPage,
                  let checks = GitHubChecks(target.statusCheckRollup?.state) else { return nil }
            return GitHubBuild(repository: nameWithOwner, branch: branch.name, commit: target.messageHeadline,
                               url: target.url.appending(path: "checks"), date: target.committedDate, checks: checks)
        }
    }

    let data: Content
}

private extension URL {
    var isWebPage: Bool { scheme == "https" && host()?.isEmpty == false }
}
