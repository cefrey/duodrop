import { describe, expect, it } from 'vitest';
import { stripBase } from '../src/index.js';

describe('alt yol öneki', () => {
  it('önek kaldırılır', () => {
    expect(stripBase('/duodrop/ws?token=x', '/duodrop')).toBe('/ws?token=x');
    expect(stripBase('/duodrop', '/duodrop')).toBe('/');
    expect(stripBase('/duodrop?a=1', '/duodrop')).toBe('/?a=1');
  });
  it('önek yoksa ya da başka yolsa dokunulmaz', () => {
    expect(stripBase('/health', '/duodrop')).toBe('/health');
    expect(stripBase('/duodropx/health', '/duodrop')).toBe('/duodropx/health');
    expect(stripBase('/health', '')).toBe('/health');
  });
});
