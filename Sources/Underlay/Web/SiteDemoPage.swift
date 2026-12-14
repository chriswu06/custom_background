import SwiftUI
import WebKit

/// What the demo shows in place of the real site: made-up mail, messages or files, without a connection.
struct SiteDemoPage: NSViewRepresentable {
    let model: SiteModel

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setAccessibilityLabel(model.site.name)
        view.loadHTMLString(Self.style + page, baseURL: nil)
        model.demoView = view
        return view
    }

    private var page: String {
        switch model.panel {
        case .gmail: Self.mail
        case .drive: Self.files
        case .claude: Self.duet
        case .maps: Self.map
        case .github: Self.repository
        default: Self.chat
        }
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    private static let style = """
        <!DOCTYPE html><meta charset="utf-8"><style>
        :root { color-scheme: light dark; --bg: light-dark(#fff, #1c1c1e); --side: light-dark(#f4f6fa, #151517); --line: light-dark(#e4e6ea, #2c2c2f);
                --text: light-dark(#222, #ddd); --dim: light-dark(#6b6f76, #8d9096); --on: light-dark(#dbe6fd, #2b3a57) }
        * { box-sizing: border-box } html, body { height: 100%; margin: 0 } input { font: inherit; color: inherit }
        body { display: grid; grid-template-columns: 200px 1fr; background: var(--bg); color: var(--text); font: 13px system-ui; cursor: default; user-select: none }
        nav { background: var(--side); border-right: 1px solid var(--line); padding: 14px 8px } nav div { padding: 7px 12px; border-radius: 8px; display: flex; justify-content: space-between }
        nav .on { background: var(--on); font-weight: 600 } nav b { display: block; padding: 4px 12px 10px } main { display: flex; flex-direction: column; min-width: 0 }
        .row { display: grid; grid-template-columns: 150px 1fr 60px; padding: 11px 18px; border-bottom: 1px solid var(--line) } .row span { color: var(--dim) } .new { font-weight: 650 }
        .row i { font-style: normal; font-weight: 400; color: var(--dim) } .top { padding: 12px 18px; border-bottom: 1px solid var(--line); font-weight: 600 }
        .say { padding: 10px 18px } .say b { margin-right: 8px } .say span { color: var(--dim); font-size: 11px } .fill { flex: 1 }
        input { margin: 12px 18px; padding: 10px 14px; border-radius: 9px; border: 1px solid var(--line); background: var(--side); outline: 0 }
        </style>
        """

    private static let mail = """
        <nav><b>Demo mail</b><div class="on">Inbox <span>3</span></div><div>Starred</div><div>Sent</div><div>Drafts <span>1</span></div><div>Archive</div></nav>
        <main><input placeholder="Search mail">
        <div class="row new"><div>Sam Reed</div><div>Ferry times <i>The 9:40 is still running, shall we take it?</i></div><span>16:02</span></div>
        <div class="row new"><div>Harbor Office</div><div>Your parcel is here <i>Open until 18:00 today</i></div><span>14:30</span></div>
        <div class="row new"><div>Lena Vogt</div><div>Photos from the cabin <i>Two attachments</i></div><span>11:15</span></div>
        <div class="row"><div>City Library</div><div>Two books are due <i>Renew them until Friday</i></div><span>Dec 12</span></div>
        <div class="row"><div>Ola Berg</div><div>Re: Saturday <i>Sounds good, see you there</i></div><span>Dec 11</span></div></main>
        """

    private static let files = """
        <nav><b>Demo drive</b><div>Home</div><div>My Drive</div><div>Shared with me</div><div class="on">Recent</div><div>Starred</div></nav>
        <main><input placeholder="Search in Drive"><div class="top">Recent</div>
        <div class="row"><div>Document</div><div>Harbor walks, draft two <i>Edited by you</i></div><span>16:20</span></div>
        <div class="row"><div>Spreadsheet</div><div>Garden plan 2027 <i>Edited by Lena Vogt</i></div><span>11:48</span></div>
        <div class="row"><div>Presentation</div><div>Ferry board, first look <i>Opened by you</i></div><span>Dec 12</span></div>
        <div class="row"><div>PDF</div><div>Timetable winter.pdf <i>Uploaded by Sam Reed</i></div><span>Dec 11</span></div>
        <div class="row"><div>Form</div><div>Who brings what on Saturday? <i>Edited by you</i></div><span>Dec 9</span></div></main>
        """

    private static let repository = """
        <nav><b>ann / harbor</b><div class="on">Code</div><div>Issues 3</div><div>Pull requests 1</div><div>Actions</div></nav>
        <main><h3>harbor</h3><p>Tide tables for small boats</p><p>src · tests · README.md</p></main>
        """

    private static let map = """
        <nav><b>Demo map</b><div class="on">Saved places</div><div>Harbor ferry</div><div>City library</div><div>Garden</div></nav>
        <main style="padding:0"><svg viewBox="0 0 800 500" preserveAspectRatio="xMidYMid slice" style="flex:1; min-height:0; width:100%; background:light-dark(#eef1ea,#22252a)">
        <path d="M0 380 Q200 320 420 400 T800 340 V500 H0Z" fill="light-dark(#b9d6ee,#27435c)"/><g stroke="light-dark(#fff,#3a3f47)" stroke-width="12" fill="none">
        <path d="M0 120 H800 M160 0 V370 M430 0 V390 M640 0 V350 M0 250 L800 210"/></g><path d="M160 120 H430 V232" stroke="#3b82f6" stroke-width="6" fill="none"/>
        <circle cx="160" cy="120" r="9" fill="#3b82f6"/><circle cx="430" cy="232" r="10" fill="#e5484d"/></svg></main>
        """

    private static let duet = """
        <nav><b>Demo Duet</b><div class="on">Messages</div><div>Garden plan</div><div>Ferry times</div></nav>
        <main><div class="top">Messages</div>
        <div class="say"><b>You</b><span>9:02</span><br>Keep an eye on the ferry timetable this week.</div>
        <div class="say"><b>Claude</b><span>9:02</span><br>I will. The 9:40 on Saturday was moved to 9:55, so I noted the new time in your plan.</div>
        <div class="say"><b>Claude</b><span>14:20</span><br>The harbor office added a late boat on Friday at 22:10. Shall I put it in the plan too?</div>
        <div class="fill"></div><input placeholder="Message Claude"></main>
        """

    private static let chat = """
        <nav><b>Demo workspace</b><div># general</div><div class="on"># garden</div><div># photos</div><div>Sam Reed <span>•</span></div><div>Lena Vogt</div></nav>
        <main><div class="top"># garden</div>
        <div class="say"><b>Lena Vogt</b><span>10:12</span><br>The beans are up!</div>
        <div class="say"><b>Sam Reed</b><span>10:15</span><br>Already? I watered them on Monday.</div>
        <div class="say"><b>Ola Berg</b><span>10:21</span><br>I can bring the small umbrella for the seedlings.</div>
        <div class="fill"></div><input placeholder="Message #garden"></main>
        """
}
