import Foundation
import Testing
@testable import UnderlayCore

@Suite struct WebSiteTests {
    let inbox = "https://mail.google.com/mail/u/0/#inbox"
    let client = "https://app.slack.com/client/T01/C01"

    func decide(_ site: WebSite, _ url: String, from page: String?, main: Bool = true, newWindow: Bool = false) -> WebSite.Decision {
        site.decide(URL(string: url)!, from: page.flatMap(URL.init(string:)), isMainFrame: main, opensWindow: newWindow)
    }

    func outside(_ url: String) -> WebSite.Decision { .openOutside(URL(string: url)!) }

    @Test func theAppStaysInItsTab() {
        #expect(decide(.gmail, "https://mail.google.com/mail/u/1/", from: inbox) == .load)
        #expect(decide(.slack, "https://app.slack.com/client/T02", from: client) == .load)
        // Sent to the sign-in page after a while, or by Sign Out.
        #expect(decide(.gmail, "https://accounts.google.com/ServiceLogin", from: inbox) == .load)
        #expect(decide(.slack, "https://app.slack.com/workspace-signin", from: client) == .load)
        #expect(decide(.slack, "https://slack.com/signin", from: client) == .load)
    }

    @Test func linksInMailAndMessagesGoToTheBrowser() {
        for link in ["https://example.com/a", "http://example.com/", "https://www.google.com/url?q=https://example.com", "https://docs.google.com/d/1",
                     "https://mail.google.com.example.com/", "https://mail.google.com@example.com/", "https://app.slack.com/client/T01", "mailto:a@example.com"] {
            #expect(decide(.gmail, link, from: inbox, newWindow: true) == outside(link), "\(link)")
            #expect(decide(.gmail, link, from: inbox) == outside(link), "\(link)")
        }
        for link in ["https://example.com/a", "https://slack.com/help", "https://accounts.google.com/x", "https://evilslack.com/signin"] {
            #expect(decide(.slack, link, from: client, newWindow: true) == outside(link), "\(link)")
        }
    }

    @Test func itsOwnWindowsOpenHere() {
        // A message in a window of its own, an attachment, another account.
        #expect(decide(.gmail, "https://mail.google.com/mail/u/0/?view=btop", from: inbox, newWindow: true) == .openWindow)
        #expect(decide(.gmail, "https://accounts.google.com/AddSession", from: inbox, newWindow: true) == .openWindow)
        #expect(decide(.slack, "https://slack.com/signin", from: client, newWindow: true) == .openWindow)
        #expect(decide(.gmail, "about:blank", from: inbox, newWindow: true) == .openWindow)
    }

    @Test func signingInMayLeadAnywhereSafe() {
        // A school's or company's own sign-in page.
        let google = "https://accounts.google.com/v3/signin/identifier", workspace = "https://acme.slack.com/sign_in"
        #expect(decide(.gmail, "https://login.example.edu/saml", from: google) == .load)
        #expect(decide(.gmail, "https://duo.example.com/", from: "https://login.example.edu/saml") == .load)
        #expect(decide(.gmail, "https://mail.google.com/mail/", from: "https://login.example.edu/saml") == .load)
        #expect(decide(.slack, "https://accounts.google.com/o/oauth2", from: workspace, newWindow: true) == .openWindow)
        #expect(decide(.slack, "https://acme.slack.com/", from: "https://app.slack.com/workspace-signin") == .load)
        #expect(decide(.gmail, "http://login.example.edu/", from: google) == .refuse(nil))
        #expect(decide(.gmail, "https://mail.google.com/mail/", from: nil) == .load)
    }

    @Test func documentsOpenInTheDriveTab() {
        let recent = "https://drive.google.com/drive/recent"
        for file in ["https://docs.google.com/document/d/1/edit", "https://docs.google.com/spreadsheets/d/1/edit", "https://docs.google.com/presentation/d/1/edit",
                     "https://drive.google.com/file/d/1/view", "https://drive.google.com/drive/folders/1"] {
            // Also when Drive asks for a new window.
            #expect(decide(.drive, file, from: recent, newWindow: true) == .load, "\(file)")
            #expect(decide(.drive, file, from: recent) == .load, "\(file)")
            #expect(WebSite.drive.isApp(URL(string: file)!))
        }
        // Filled by the page afterwards.
        #expect(decide(.drive, "about:blank", from: recent, newWindow: true) == .openWindow)
        // Choosing an account, which the page waits for.
        #expect(decide(.drive, "https://accounts.google.com/AccountChooser", from: recent, newWindow: true) == .openWindow)
        for link in ["https://example.com/", "https://www.google.com/url?q=https://example.com", "https://docs.google.com.example.com/document"] {
            #expect(decide(.drive, link, from: "https://docs.google.com/document/d/1/edit", newWindow: true) == outside(link), "\(link)")
        }
        #expect(decide(.drive, recent, from: "https://accounts.google.com/v3/signin/identifier") == .load)
    }

    @Test func anotherAccountOpensInTheTab() {
        // Gmail opens another account as a new window.
        #expect(decide(.gmail, "https://mail.google.com/mail/u/1/", from: inbox, newWindow: true) == .load)
        #expect(decide(.gmail, "https://mail.google.com/mail/u/1/#inbox", from: inbox, newWindow: true) == .load)
        #expect(decide(.drive, "https://drive.google.com/drive/u/1/recent", from: "https://drive.google.com/drive/recent", newWindow: true) == .load)
        // A message, an attachment or a page to print are still windows of the app's own.
        #expect(decide(.gmail, "https://mail.google.com/mail/u/0/?ui=2&view=pt&th=1", from: inbox, newWindow: true) == .openWindow)
        #expect(decide(.gmail, "https://mail.google.com/mail/u/0/?ui=2&ik=1&attid=0.1&view=att", from: inbox, newWindow: true) == .openWindow)
    }

    @Test func aWindowThatAddedAnAccountEndsInTheTab() {
        let add = URL(string: "https://accounts.google.com/AddSession?continue=https%3A%2F%2Fdrive.google.com%2Fdrive%2Fu%2F1%2Frecent")!
        func back(_ site: WebSite, _ url: String, startedAt start: URL?) -> Bool { site.isBackFromAccounts(URL(string: url)!, windowStartedAt: start) }
        #expect(back(.drive, "https://drive.google.com/drive/u/1/recent", startedAt: add))
        #expect(back(.drive, "https://docs.google.com/document/u/1/d/1/edit", startedAt: add))
        #expect(back(.gmail, "https://mail.google.com/mail/u/1/", startedAt: add))
        for start in ["https://accounts.google.com/AccountChooser?continue=x", "https://accounts.google.com/v3/signin/identifier?flowEntry=AddSession",
                      "https://accounts.google.com/SignOutOptions", "https://accounts.google.com/ServiceLogin?service=writely"] {
            #expect(back(.drive, "https://drive.google.com/drive/my-drive", startedAt: URL(string: start)), "\(start)")
        }
        // On the way, where Google sets the cookies of the new account: the window loads it itself.
        #expect(!back(.drive, "https://drive.google.com/accounts/SetOSID?authuser=1&continue=x", startedAt: add))
        #expect(!back(.gmail, "https://mail.google.com/accounts/SetOSID?authuser=1", startedAt: add))
        #expect(!back(.gmail, "https://mail.google.com/mail/u/0/?ui=2&view=btop", startedAt: add))
        // Sign-ins that answer the page that opened them.
        for start in ["https://accounts.google.com/o/oauth2/v2/auth?client_id=1", "https://accounts.google.com/gsi/select?client_id=1",
                      "https://accounts.google.com/signin/oauth/consent?x=1"] {
            #expect(!back(.drive, "https://drive.google.com/drive/recent", startedAt: URL(string: start)), "\(start)")
        }
        // Windows that didn't start at Google's accounts, and other sites.
        #expect(!back(.drive, "https://drive.google.com/drive/recent", startedAt: URL(string: "https://drive.google.com/drive/recent")))
        #expect(!back(.drive, "https://drive.google.com/drive/recent", startedAt: nil))
        #expect(!back(.drive, "https://drive.google.com/drive/recent", startedAt: URL(string: "https://accounts.google.com.example.com/AddSession")))
        #expect(!back(.slack, client, startedAt: add))
        #expect(!back(.duet, "https://claude.ai/messages", startedAt: add))
    }

    @Test func signingInToClaudeStaysInTheTab() {
        let login = "https://claude.ai/login?returnTo=%2Fmessages", duet = "https://claude.ai/messages"
        #expect(WebSite.duet.isApp(URL(string: duet)!))
        #expect(WebSite.duet.isApp(URL(string: "https://claude.ai/chat/1")!))
        #expect(!WebSite.duet.isApp(URL(string: login)!))
        #expect(!WebSite.duet.isApp(URL(string: "https://claude.ai/magic-link#x")!))
        #expect(decide(.duet, login, from: duet) == .load)
        #expect(decide(.duet, "https://accounts.google.com/o/oauth2/v2/auth", from: login, newWindow: true) == .openWindow)
        #expect(decide(.duet, "https://appleid.apple.com/auth/authorize", from: login, newWindow: true) == .openWindow)
        // A company's own sign-in page.
        #expect(decide(.duet, "https://login.example.com/saml", from: login) == .load)
        #expect(decide(.duet, duet, from: "https://login.example.com/saml") == .load)
        for link in ["https://example.com/", "https://claude.ai.example.com/messages", "https://support.claude.com/en"] {
            #expect(decide(.duet, link, from: duet, newWindow: true) == outside(link), "\(link)")
        }
    }

    @Test func mapsIsWazeAndKeepsItsOwnPagesOnly() {
        let map = "https://www.waze.com/live-map"
        for url in [map, "https://www.waze.com/live-map/directions?to=ll.52.5%2C13.4", "https://www.waze.com/en/live-map", "https://www.waze.com/de/live-map/directions", "https://www.waze.com/ul?ll=1%2C2"] {
            #expect(WebSite.maps.isApp(URL(string: url)!), "\(url)")
            #expect(decide(.maps, url, from: map, newWindow: true) == .load)
        }
        for link in ["https://www.waze.com/about", "https://example.com/", "https://www.waze.com.example.com/live-map", "http://www.waze.com/live-map"] {
            #expect(decide(.maps, link, from: map, newWindow: true) == outside(link), "\(link)")
        }
    }

    @Test func allOfGitHubStaysInItsTab() {
        let home = "https://github.com/"
        for url in [home, "https://github.com/ann/harbor/pull/4", "https://gist.github.com/ann/1", "https://github.com/notifications"] {
            #expect(WebSite.github.isApp(URL(string: url)!), "\(url)")
            #expect(decide(.github, url, from: home, newWindow: true) == .load)
        }
        #expect(!WebSite.github.isApp(URL(string: "https://github.com/login")!))
        #expect(decide(.github, "https://github.com/login", from: home) == .load)
        #expect(decide(.github, "https://ann.github.io/", from: home) == outside("https://ann.github.io/"))
    }

    @Test func onlyTheMapMayAskWhereTheMacIs() {
        #expect(WebSite.maps.mayAskForLocation(scheme: "https", host: "www.waze.com"))
        for (scheme, host) in [("http", "www.waze.com"), ("https", "waze.com.example.com"), ("https", "accounts.google.com"), ("https", "")] {
            #expect(!WebSite.maps.mayAskForLocation(scheme: scheme, host: host))
        }
        #expect(!WebSite.gmail.mayAskForLocation(scheme: "https", host: "mail.google.com"))
    }

    @Test func routesByCarAreWazesAndOthersAreAppleMaps() {
        let start = TravelPlace(name: "Home", address: "1 Quay St", latitude: 52.5163, longitude: 13.3777)
        let end = TravelPlace(name: "Café & Bar", address: "1 Main St +2", latitude: -33.9, longitude: 18.4)
        let drive = travelRoute(from: start, to: end, by: .driving)
        #expect(drive.absoluteString == "https://www.waze.com/live-map/directions?from=ll.52.5163%2C13.3777&to=ll.-33.9%2C18.4")
        #expect(WebSite.maps.isApp(drive))
        let walk = travelRoute(from: start, to: end, by: .walking)
        #expect(walk.absoluteString == "https://maps.apple.com/?saddr=Home%2C%201%20Quay%20St&daddr=Caf%C3%A9%20%26%20Bar%2C%201%20Main%20St%20%2B2&dirflg=w")
        #expect(travelRoute(from: start, to: end, by: .transit).absoluteString.hasSuffix("&dirflg=r"))
        #expect(!WebSite.maps.isApp(walk))
    }

    @Test func otherKindsOfLink() {
        #expect(decide(.gmail, "file:///etc/passwd", from: inbox) == .refuse("file"))
        #expect(decide(.gmail, "javascript:alert(1)", from: inbox, newWindow: true) == .refuse("javascript"))
        // Slack offers to open its own app; the tab is there instead of it.
        #expect(decide(.slack, "slack://open?team=T01", from: client) == .refuse(nil))
        #expect(decide(.gmail, "blob:https://mail.google.com/1", from: inbox) == .load)
        #expect(decide(.gmail, "blob:https://example.com/1", from: inbox) == .refuse("blob"))
    }

    @Test func framesLoadWhatThePageNeeds() {
        for url in ["https://ogs.google.com/x", "about:blank", "data:text/html,x", "blob:https://mail.google.com/1", "about:srcdoc"] {
            #expect(decide(.gmail, url, from: inbox, main: false) == .load, "\(url)")
        }
        #expect(decide(.gmail, "http://example.com/", from: inbox, main: false) == .refuse(nil))
        #expect(decide(.gmail, "file:///x", from: inbox, main: false) == .refuse(nil))
    }

    @Test func theAppIsToldFromTheWayThere() {
        #expect(WebSite.gmail.isApp(URL(string: inbox)!))
        #expect(!WebSite.gmail.isApp(URL(string: "https://accounts.google.com/")!))
        #expect(!WebSite.gmail.isApp(URL(string: "http://mail.google.com/")!))
        #expect(WebSite.slack.isApp(URL(string: client)!))
        #expect(!WebSite.slack.isApp(URL(string: "https://app.slack.com/workspace-signin")!))
        #expect(WebSite.gmail.isRefusal(URL(string: "https://accounts.google.com/v3/signin/rejected?x=1")!))
        #expect(!WebSite.gmail.isRefusal(URL(string: "https://accounts.google.com/v3/signin/identifier")!))
    }

    // MARK: Badges

    @Test func gmailsFeedHasTheNumber() {
        let feed = "<?xml version=\"1.0\"?><feed version=\"0.3\"><title>Gmail - Inbox</title><fullcount>12</fullcount><entry><title>&lt;fullcount>99</title></entry></feed>"
        #expect(gmailUnread(feed: feed) == .count(12))
        #expect(gmailUnread(feed: "<feed><fullcount>0</fullcount></feed>") == TabBadge.none)
        #expect(gmailUnread(feed: "<html>Sign in</html>") == nil)
    }

    @Test func gmailsTitleHelpsWhileTheInboxIsOpen() {
        let address = URL(string: inbox)
        #expect(gmailUnread(title: "Inbox (3) - me@example.com - Gmail", address: address) == .count(3))
        #expect(gmailUnread(title: "Posteingang (1.204) - me@example.com - Gmail", address: address) == .count(1204))
        #expect(gmailUnread(title: "Inbox - me@example.com - Gmail", address: address) == TabBadge.none)
        #expect(gmailUnread(title: "Gmail", address: address) == nil)
        #expect(gmailUnread(title: "Drafts (2) - me@example.com - Gmail", address: URL(string: "https://mail.google.com/mail/u/0/#drafts")) == nil)
    }

    @Test func slacksTitleHasTheNumber() {
        #expect(slackUnread(title: "general (Channel) - Acme - Slack") == TabBadge.none)
        #expect(slackUnread(title: "general (Channel) - Acme - 1 new item - Slack") == .count(1))
        #expect(slackUnread(title: "! general (Channel) - Acme - 14 new items - Slack") == .count(14))
        #expect(slackUnread(title: "(3) Sam (DM) - Acme - Slack") == .count(3))
        #expect(slackUnread(title: "* general (Channel) - Acme - Slack") == .dot)
        #expect(slackUnread(title: "! general (Channel) - Acme - Slack") == .dot)
        #expect(slackUnread(title: "2 new items plan (Channel) - Acme - Slack") == TabBadge.none)
    }

    @Test func badgesFitTheTab() {
        #expect(TabBadge.none.text == nil)
        #expect(TabBadge.dot.text == "")
        #expect(TabBadge.count(7).text == "7")
        #expect(TabBadge.count(250).text == "99+")
        #expect(TabBadge.count(0).text == nil)
    }

    @Test func theyAreTabsLikeAnyOther() {
        #expect(PanelID.gmail.title == "Gmail" && PanelID.slack.title == "Slack")
        let ids = PanelList(order: [], disabled: [], built: Set(PanelID.allCases)).ids
        #expect(ids.firstIndex(of: .slack) == ids.firstIndex(of: .gmail)! + 1)
    }
}
