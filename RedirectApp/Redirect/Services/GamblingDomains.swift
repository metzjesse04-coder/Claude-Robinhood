import Foundation

/// Gambling websites blocked by name, on top of whatever the user picks.
///
/// Keep this list under 50 entries: Apple caps the number of domains in a
/// `.specific` web content filter. For broader coverage, move to a filtering
/// DNS service later. Review this list regularly; sites change.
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
    ]
}

/// Names of popular US betting apps, shown as a checklist next to Apple's app picker.
enum GamblingApps {
    static let common = [
        "DraftKings", "FanDuel", "BetMGM", "Caesars Sportsbook", "ESPN BET", "Fanatics Sportsbook",
        "bet365", "Hard Rock Bet", "BetRivers", "PrizePicks", "Underdog Fantasy", "Sleeper",
        "Chumba Casino", "Stake", "Kalshi", "Polymarket",
    ]
}
