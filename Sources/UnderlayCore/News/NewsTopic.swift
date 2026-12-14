import Foundation

/// A subject with several sources, whose stories are mixed.
public struct NewsTopic: Equatable, Identifiable, Sendable {
    public let name: String
    public let symbolName: String
    public let sources: [NewsSource]

    public var id: String { name }

    private init(_ name: String, _ symbolName: String, _ sources: [(String, String)]) {
        self.name = name
        self.symbolName = symbolName
        self.sources = sources.map { NewsSource(name: $0.0, feed: URL(string: $0.1)!) }
    }

    /// All of these answered on 2026-12-14.
    public static let all = [
        NewsTopic("World", "globe", [("BBC News", "https://feeds.bbci.co.uk/news/world/rss.xml"), ("Al Jazeera", "https://www.aljazeera.com/xml/rss/all.xml"),
                                     ("NPR", "https://feeds.npr.org/1004/rss.xml"), ("The Guardian", "https://www.theguardian.com/world/rss")]),
        NewsTopic("U.S.", "flag", [("NPR", "https://feeds.npr.org/1003/rss.xml"), ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/US.xml"),
                                   ("CBS News", "https://www.cbsnews.com/latest/rss/us")]),
        NewsTopic("Politics", "building.columns", [("NPR", "https://feeds.npr.org/1014/rss.xml"), ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/Politics.xml"),
                                                   ("BBC News", "https://feeds.bbci.co.uk/news/politics/rss.xml")]),
        NewsTopic("Business", "chart.line.uptrend.xyaxis", [("BBC News", "https://feeds.bbci.co.uk/news/business/rss.xml"), ("NPR", "https://feeds.npr.org/1006/rss.xml"),
                                                            ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/Business.xml")]),
        NewsTopic("Technology", "cpu", [("The Verge", "https://www.theverge.com/rss/index.xml"), ("Ars Technica", "https://feeds.arstechnica.com/arstechnica/index"),
                                        ("BBC News", "https://feeds.bbci.co.uk/news/technology/rss.xml"), ("The Guardian", "https://www.theguardian.com/technology/rss")]),
        NewsTopic("Science", "atom", [("Nature", "https://www.nature.com/nature.rss"), ("BBC News", "https://feeds.bbci.co.uk/news/science_and_environment/rss.xml"),
                                      ("Ars Technica", "https://arstechnica.com/science/feed/")]),
        NewsTopic("Climate", "leaf", [("NPR", "https://feeds.npr.org/1167/rss.xml"), ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/Climate.xml")]),
        NewsTopic("Health", "heart", [("NPR", "https://feeds.npr.org/1128/rss.xml"), ("BBC News", "https://feeds.bbci.co.uk/news/health/rss.xml"),
                                      ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/Health.xml")]),
        NewsTopic("Sports", "sportscourt", [("ESPN", "https://www.espn.com/espn/rss/news"), ("BBC Sport", "https://feeds.bbci.co.uk/sport/rss.xml"),
                                            ("The Guardian", "https://www.theguardian.com/sport/rss")]),
        NewsTopic("Culture", "theatermasks", [("NPR", "https://feeds.npr.org/1008/rss.xml"), ("BBC News", "https://feeds.bbci.co.uk/news/entertainment_and_arts/rss.xml"),
                                              ("The New York Times", "https://rss.nytimes.com/services/xml/rss/nyt/Arts.xml")]),
    ]
}
