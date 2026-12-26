/**
 * Decides whether a bank transaction is gambling.
 *
 * Three signals, strongest first:
 *  1. Plaid's personal finance category (ENTERTAINMENT_CASINOS_AND_GAMBLING).
 *  2. A card merchant category code (MCC), when the data source provides one.
 *  3. Known gambling merchant names, including card descriptors like "PAYPAL *FANDUEL".
 */

export interface ClassifiableTransaction {
  name: string;
  merchantName?: string | null;
  category?: string | null;
  mcc?: string | null;
}

export type GamblingMatch =
  | { isGambling: true; reason: 'category' | 'mcc' | 'merchant'; matched: string }
  | { isGambling: false };

const GAMBLING_CATEGORIES = new Set(['ENTERTAINMENT_CASINOS_AND_GAMBLING']);

/** 7995 betting, 7800 government lotteries, 7801 internet gambling, 7802 horse/dog racing. */
const GAMBLING_MCCS = new Set(['7995', '7800', '7801', '7802']);

/**
 * Patterns run against lower-case text with punctuation turned into spaces.
 * Keep them specific: "caesars" alone would also match a hotel stay, and
 * "fanatics" alone would match a jersey purchase.
 */
const GAMBLING_MERCHANTS: Array<{ label: string; pattern: RegExp }> = [
  { label: 'DraftKings', pattern: /\bdraft ?kings\b|\bdk ?sportsbook\b/ },
  { label: 'FanDuel', pattern: /\bfan ?duel\b/ },
  { label: 'BetMGM', pattern: /\bbet ?mgm\b/ },
  { label: 'Caesars Sportsbook', pattern: /\bcaesars sportsbook\b/ },
  { label: 'ESPN BET', pattern: /\bespn ?bet\b/ },
  { label: 'bet365', pattern: /\bbet ?365\b/ },
  { label: 'BetRivers', pattern: /\bbet ?rivers\b|\brush street interactive\b/ },
  { label: 'Fanatics Sportsbook', pattern: /\bfanatics (sportsbook|betting|casino)\b/ },
  { label: 'Hard Rock Bet', pattern: /\bhard ?rock ?bet\b/ },
  { label: 'PointsBet', pattern: /\bpoints ?bet\b/ },
  { label: 'Bovada', pattern: /\bbovada\b/ },
  { label: 'BetOnline', pattern: /\bbetonline\b/ },
  { label: 'MyBookie', pattern: /\bmy ?bookie\b/ },
  { label: 'PrizePicks', pattern: /\bprize ?picks\b/ },
  { label: 'Underdog Fantasy', pattern: /\bunderdog (fantasy|sports)\b/ },
  { label: 'Stake', pattern: /\bstake (com|us)\b/ },
  { label: 'Chumba Casino', pattern: /\bchumba\b/ },
  { label: 'LuckyLand Slots', pattern: /\bluckyland\b/ },
  { label: 'Pulsz', pattern: /\bpulsz\b/ },
  { label: 'WOW Vegas', pattern: /\bwow ?vegas\b/ },
  { label: 'McLuck', pattern: /\bmcluck\b/ },
  { label: 'High 5 Casino', pattern: /\bhigh ?5 ?casino\b/ },
  // Prediction markets
  { label: 'Kalshi', pattern: /\bkalshi\b/ },
  { label: 'Polymarket', pattern: /\bpolymarket\b/ },
  { label: 'PredictIt', pattern: /\bpredictit\b/ },
  { label: 'Novig', pattern: /\bnovig\b/ },
  // Pick'em and sweepstakes sportsbooks
  { label: 'Sleeper Picks', pattern: /\bsleeper (picks|fantasy)\b/ },
  { label: 'Betr', pattern: /\bbetr (picks|app|inc)\b/ },
  { label: 'ParlayPlay', pattern: /\bparlay ?play\b/ },
  { label: 'Dabble', pattern: /\bdabble (fantasy|sports|app)\b/ },
  { label: 'Fliff', pattern: /\bfliff\b/ },
  { label: 'Rebet', pattern: /\brebet\b/ },
  { label: 'Thrillzz', pattern: /\bthrillzz\b/ },
  { label: 'Sportzino', pattern: /\bsportzino\b/ },
  // More sportsbooks and casinos
  { label: 'theScore Bet', pattern: /\bthe ?score ?bet\b/ },
  { label: 'betPARX', pattern: /\bbet ?parx\b/ },
  { label: 'Bally Bet', pattern: /\bbally ?bet\b/ },
  { label: 'Golden Nugget Casino', pattern: /\bgolden nugget (online|casino)\b/ },
  { label: 'Borgata Online', pattern: /\bborgata online\b/ },
  { label: 'PokerStars', pattern: /\bpoker ?stars\b/ },
  { label: 'WSOP', pattern: /\bwsop\b/ },
  { label: 'Global Poker', pattern: /\bglobal ?poker\b/ },
  // More sweepstakes casinos
  { label: 'Fortune Coins', pattern: /\bfortune ?coins\b/ },
  { label: 'Crown Coins', pattern: /\bcrown ?coins\b/ },
  { label: 'Funrize', pattern: /\bfunrize\b/ },
  { label: 'Zula Casino', pattern: /\bzula (casino|gaming)\b/ },
  { label: 'RealPrize', pattern: /\breal ?prize\b/ },
  { label: 'Hello Millions', pattern: /\bhello ?millions\b/ },
  { label: 'Jackpota', pattern: /\bjackpota\b/ },
  { label: 'Legendz', pattern: /\blegendz\b/ },
  { label: 'NoLimitCoins', pattern: /\bno ?limit ?coins\b/ },
  { label: 'MyPrize', pattern: /\bmy ?prize ?us\b/ },
  { label: 'Rolling Riches', pattern: /\brolling ?riches\b/ },
  { label: 'Dingdingding', pattern: /\bding ?ding ?ding\b/ },
  // Offshore and crypto casinos
  { label: 'BetUS', pattern: /\bbetus\b/ },
  { label: 'Ignition Casino', pattern: /\bignition (casino|poker)\b/ },
  { label: 'Roobet', pattern: /\broobet\b/ },
  { label: 'Rollbit', pattern: /\brollbit\b/ },
];

export function normalizeDescriptor(text: string): string {
  return text
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

export function classifyTransaction(tx: ClassifiableTransaction): GamblingMatch {
  if (tx.category && GAMBLING_CATEGORIES.has(tx.category)) {
    return { isGambling: true, reason: 'category', matched: tx.category };
  }
  if (tx.mcc && GAMBLING_MCCS.has(tx.mcc)) {
    return { isGambling: true, reason: 'mcc', matched: tx.mcc };
  }
  const text = normalizeDescriptor(`${tx.merchantName ?? ''} ${tx.name}`);
  for (const merchant of GAMBLING_MERCHANTS) {
    if (merchant.pattern.test(text)) {
      return { isGambling: true, reason: 'merchant', matched: merchant.label };
    }
  }
  return { isGambling: false };
}
