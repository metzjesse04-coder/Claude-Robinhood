import { describe, expect, it } from 'vitest';
import { loadConfig } from '../src/config.js';

describe('ENCRYPTION_KEY', () => {
  it('uses a 64-character hex key as is', () => {
    expect(loadConfig({ ENCRYPTION_KEY: 'ab'.repeat(32) }).ENCRYPTION_KEY).toBe('ab'.repeat(32));
  });

  it('turns a long random string into a 32-byte key', () => {
    const key = loadConfig({ ENCRYPTION_KEY: 'a-host-generated-secret-value-0123456789' }).ENCRYPTION_KEY;
    expect(key).toMatch(/^[0-9a-f]{64}$/);
  });

  it('rejects short keys', () => {
    expect(() => loadConfig({ ENCRYPTION_KEY: 'too-short' })).toThrow();
  });
});
