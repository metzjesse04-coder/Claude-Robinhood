/**
 * Betting domains the Betting Blocker refuses to look up. A domain also covers
 * every subdomain (blocking draftkings.com blocks sportsbook.draftkings.com and
 * the app's own API hosts under it).
 *
 * Covers sportsbooks, daily fantasy pick'em, prediction markets, sweepstakes
 * casinos and offshore books. Keep entries specific: blocking a whole company
 * domain (e.g. caesars.com) would also block hotel bookings. Review regularly.
 */
export const BLOCKED_DOMAINS: readonly string[] = [
  // Sportsbooks
  'draftkings.com',
  'draftkings.io',
  'dkapi.com',
  'fanduel.com',
  'fanduel.io',
  'betmgm.com',
  'sportsbook.caesars.com',
  'caesarssportsbook.com',
  'williamhill.com',
  'espnbet.com',
  'thescore.bet',
  'bet365.com',
  'betrivers.com',
  'rushstreetinteractive.com',
  'sportsbook.fanatics.com',
  'betfanatics.com',
  'hardrock.bet',
  'hardrockbet.com',
  'betparx.com',
  'ballybet.com',
  'betway.com',
  'unibet.com',
  'pointsbet.com',
  'circasports.com',
  'wynnbet.com',
  'betfred.com',
  'borgataonline.com',
  'goldennuggetcasino.com',
  'pokerstars.com',
  'pokerstarsusa.com',
  'wsop.com',
  'ggpoker.com',
  // Daily fantasy pick'em and sweepstakes sportsbooks
  'prizepicks.com',
  'underdogfantasy.com',
  'underdogsports.com',
  'sleeper.com',
  'betr.app',
  'parlayplay.io',
  'dabble.com',
  'fliff.com',
  'rebet.app',
  'thrillzz.com',
  'novig.us',
  'novig.com',
  'sportzino.com',
  // Prediction markets
  'kalshi.com',
  'polymarket.com',
  'predictit.org',
  'prophetx.co',
  // Sweepstakes and social casinos
  'stake.us',
  'stake.com',
  'chumbacasino.com',
  'luckylandslots.com',
  'globalpoker.com',
  'pulsz.com',
  'pulszbingo.com',
  'wowvegas.com',
  'mcluck.com',
  'high5casino.com',
  'rollingriches.com',
  'crowncoinscasino.com',
  'fortunecoins.com',
  'funrize.com',
  'zulacasino.com',
  'modo.us',
  'realprize.com',
  'hellomillions.com',
  'spree.com',
  'jackpota.com',
  'rolla.com',
  'legendz.com',
  'nolimitcoins.com',
  'myprize.us',
  'moonspin.us',
  'lonestarcasino.com',
  'scratchful.com',
  'dingdingding.com',
  'luckybird.io',
  'goldtreasurecasino.com',
  'sweepnext.com',
  // Offshore books
  'bovada.lv',
  'bovada.com',
  'betonline.ag',
  'mybookie.ag',
  'betus.com.pa',
  'sportsbetting.ag',
  'everygame.eu',
  'xbet.ag',
  'bookmaker.eu',
  'heritagesports.eu',
  'betnow.eu',
  'lowvig.ag',
  'wildcasino.ag',
  'ignitioncasino.eu',
  'bitstarz.com',
  'roobet.com',
  'rollbit.com',
  'shuffle.com',
  'bc.game',
  'duelbits.com',
];

const HOSTS = new Set(BLOCKED_DOMAINS);

/** True if `name` is a blocked domain or a subdomain of one. */
export function isBlockedDomain(name: string): boolean {
  let host = name.toLowerCase().replace(/\.$/, '');
  for (;;) {
    if (HOSTS.has(host)) return true;
    const dot = host.indexOf('.');
    if (dot === -1) return false;
    host = host.slice(dot + 1);
  }
}
