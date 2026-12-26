import Foundation

/// Gambling websites blocked by name, on top of whatever the user picks.
///
/// Keep this list under 50 entries: Apple caps the number of domains in a
/// `.specific` web content filter. The Betting Blocker (DNS, on the server)
/// covers far more, including apps. Review this list regularly; sites change.
enum GamblingDomains {
    static let all: [String] = [
        // Sportsbooks
        "draftkings.com",
        "fanduel.com",
        "betmgm.com",
        "sportsbook.caesars.com",
        "espnbet.com",
        "bet365.com",
        "betrivers.com",
        "sportsbook.fanatics.com",
        "hardrock.bet",
        "bovada.lv",
        "betonline.ag",
        "mybookie.ag",
        // Daily fantasy / pick'em
        "prizepicks.com",
        "underdogfantasy.com",
        // Online and sweepstakes casinos
        "stake.com",
        "stake.us",
        "chumbacasino.com",
        "luckylandslots.com",
        "pulsz.com",
        "wowvegas.com",
        "mcluck.com",
        "high5casino.com",
        "rollingriches.com",
        "crowncoinscasino.com",
        "fortunecoins.com",
        "funrize.com",
        "realprize.com",
        "hellomillions.com",
        "globalpoker.com",
        // Prediction markets
        "kalshi.com",
        "polymarket.com",
        "predictit.org",
        "prophetx.co",
        "novig.us",
        // More sportsbooks and pick'em
        "thescore.bet",
        "betparx.com",
        "ballybet.com",
        "fliff.com",
        "betr.app",
        "dabble.com",
        "parlayplay.io",
    ]
}

/// Names of popular US betting apps, shown as a checklist next to Apple's app picker.
enum GamblingApps {
    struct Group: Identifiable {
        let title: String
        let apps: [String]
        var id: String { title }
    }

    static let groups = [
        Group(title: "Sportsbooks", apps: [
            "DraftKings", "FanDuel", "BetMGM", "Caesars Sportsbook", "Fanatics Sportsbook", "bet365",
            "theScore Bet", "ESPN BET", "Hard Rock Bet", "BetRivers", "Bally Bet", "betPARX", "Fliff", "Novig",
        ]),
        Group(title: "Prediction markets", apps: [
            "Kalshi", "Polymarket", "ProphetX",
        ]),
        Group(title: "Fantasy & pick'em", apps: [
            "PrizePicks", "Underdog Fantasy", "Sleeper", "DraftKings Pick6", "Betr", "Dabble", "ParlayPlay",
        ]),
        Group(title: "Casinos & sweepstakes", apps: [
            "DraftKings Casino", "FanDuel Casino", "BetMGM Casino", "Caesars Palace Online", "Golden Nugget",
            "Chumba Casino", "Stake", "Pulsz", "WOW Vegas", "McLuck", "High 5 Casino",
        ]),
    ]

    static var common: [String] { groups.flatMap(\.apps) }
}
