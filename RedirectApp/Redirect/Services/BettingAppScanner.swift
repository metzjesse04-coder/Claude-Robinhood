import UIKit

/// Looks for betting apps on this phone by asking iOS whether their link
/// addresses (URL schemes) can be opened. iOS only answers for addresses listed
/// in Info.plist under LSApplicationQueriesSchemes (at most 50), and only says
/// yes or no: nothing leaves the phone.
///
/// The addresses are best guesses and some apps don't register one, so a
/// missing app isn't proof it isn't installed. Confirm hits on a real device.
enum BettingAppScanner {

    /// URL scheme → the app name shown to the user (matching GamblingApps).
    static let schemes: [(scheme: String, app: String)] = [
        ("draftkings", "DraftKings"), ("dksb", "DraftKings"), ("dkcasino", "DraftKings Casino"),
        ("dkpick6", "DraftKings Pick6"),
        ("fanduel", "FanDuel"), ("fanduelsportsbook", "FanDuel"), ("fdsportsbook", "FanDuel"),
        ("fanduelcasino", "FanDuel Casino"),
        ("betmgm", "BetMGM"), ("betmgmcasino", "BetMGM Casino"),
        ("caesars", "Caesars Sportsbook"), ("caesarssportsbook", "Caesars Sportsbook"),
        ("caesarscasino", "Caesars Palace Online"),
        ("bet365", "bet365"),
        ("fanatics", "Fanatics Sportsbook"), ("fanaticssportsbook", "Fanatics Sportsbook"),
        ("thescore", "theScore Bet"), ("thescorebet", "theScore Bet"),
        ("espnbet", "ESPN BET"),
        ("hardrockbet", "Hard Rock Bet"),
        ("betrivers", "BetRivers"),
        ("ballybet", "Bally Bet"),
        ("betparx", "betPARX"),
        ("fliff", "Fliff"),
        ("novig", "Novig"),
        ("kalshi", "Kalshi"),
        ("polymarket", "Polymarket"),
        ("prophetx", "ProphetX"),
        ("prizepicks", "PrizePicks"),
        ("underdog", "Underdog Fantasy"), ("underdogfantasy", "Underdog Fantasy"),
        ("sleeper", "Sleeper"),
        ("betr", "Betr"),
        ("dabble", "Dabble"),
        ("parlayplay", "ParlayPlay"),
        ("goldennugget", "Golden Nugget"),
        ("chumba", "Chumba Casino"), ("chumbacasino", "Chumba Casino"),
        ("stake", "Stake"), ("stakeus", "Stake"),
        ("pulsz", "Pulsz"),
        ("wowvegas", "WOW Vegas"),
        ("mcluck", "McLuck"),
        ("high5casino", "High 5 Casino"),
    ]

    /// Names of betting apps found on this phone, in list order, without repeats.
    @MainActor
    static func scan() -> [String] {
        var found: [String] = []
        for entry in schemes where !found.contains(entry.app) {
            if let url = URL(string: "\(entry.scheme)://"), UIApplication.shared.canOpenURL(url) {
                found.append(entry.app)
            }
        }
        return GamblingApps.common.filter(found.contains)
    }
}
