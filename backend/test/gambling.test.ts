import { describe, expect, it } from 'vitest';
import { classifyTransaction } from '../src/detection/gambling.js';

describe('classifyTransaction', () => {
  it.each([
    ['DraftKings', null],
    ['DK*SPORTSBOOK 617-986-6744', null],
    ['PAYPAL *FANDUEL', null],
    ['BETMGM LLC', null],
    ['Caesars Sportsbook', null],
    ['ESPN BET', null],
    ['Hard Rock Bet', null],
    ['PRIZEPICKS.COM', null],
    ['STAKE.US', null],
    ['VGW CHUMBA CASINO', null],
  ])('flags %s by merchant name', (name, merchantName) => {
    expect(classifyTransaction({ name, merchantName })).toMatchObject({ isGambling: true, reason: 'merchant' });
  });

  it('flags Plaid’s gambling category even for an unknown merchant', () => {
    expect(
      classifyTransaction({ name: 'RIVERBOAT CASINO', category: 'ENTERTAINMENT_CASINOS_AND_GAMBLING' }),
    ).toEqual({ isGambling: true, reason: 'category', matched: 'ENTERTAINMENT_CASINOS_AND_GAMBLING' });
  });

  it('flags gambling merchant category codes', () => {
    expect(classifyTransaction({ name: 'ACME GAMING', mcc: '7995' })).toMatchObject({ isGambling: true, reason: 'mcc' });
  });

  it.each([
    'STEAKHOUSE 55',
    'Caesars Palace Hotel',
    'Fanatics.com jersey',
    'Hard Rock Cafe',
    'Underdog Pizza',
    'MISTAKE REFUND',
    'Kroger',
  ])('does not flag %s', (name) => {
    expect(classifyTransaction({ name })).toEqual({ isGambling: false });
  });
});
