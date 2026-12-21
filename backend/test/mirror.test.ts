import { describe, expect, it } from 'vitest';
import { decideMirror } from '../src/services/mirror.js';

const base = {
  gambleCents: 5_000,
  percent: 100,
  dailyCapCents: 20_000,
  alreadyMirroredTodayCents: 0,
  availableBalanceCents: 500_000,
  bufferCents: 10_000,
};

describe('decideMirror', () => {
  it('matches the charge at 100%', () => {
    expect(decideMirror(base)).toEqual({ action: 'transfer', amountCents: 5_000 });
  });

  it('applies the chosen percentage', () => {
    expect(decideMirror({ ...base, percent: 50 })).toEqual({ action: 'transfer', amountCents: 2_500 });
  });

  it('trims to what is left of the daily cap', () => {
    expect(decideMirror({ ...base, alreadyMirroredTodayCents: 18_000 })).toEqual({ action: 'transfer', amountCents: 2_000 });
  });

  it('skips once the daily cap is used up', () => {
    expect(decideMirror({ ...base, alreadyMirroredTodayCents: 20_000 })).toMatchObject({ action: 'skip', reason: 'daily_cap' });
  });

  it('never leaves checking below the buffer', () => {
    expect(decideMirror({ ...base, availableBalanceCents: 14_000 })).toMatchObject({ action: 'skip', reason: 'low_balance' });
    expect(decideMirror({ ...base, availableBalanceCents: 15_000 })).toEqual({ action: 'transfer', amountCents: 5_000 });
  });

  it('skips when the bank does not report a balance', () => {
    expect(decideMirror({ ...base, availableBalanceCents: null })).toMatchObject({ action: 'skip', reason: 'balance_unknown' });
  });
});
