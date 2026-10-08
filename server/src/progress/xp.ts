import type { Mode } from '../game/engine.js';

/** Bir sonraki level için gereken XP: 100 · level^1.5 (L1→100, L2→283, L5→1118, L10→3162) */
export function xpToNext(level: number): number {
  return Math.round(100 * level ** 1.5);
}

export type Outcome = 'win' | 'loss' | 'draw' | 'coop' | 'quit';

/** Maç sonu XP'si. Terk eden XP alamaz; kazanan bonus alır. */
export function matchXp(score: number, outcome: Outcome): number {
  if (outcome === 'quit') return 0;
  const bonus = { win: 30, draw: 15, loss: 0, coop: 15 }[outcome];
  return 20 + Math.floor(score / 20) + bonus;
}

/** XP ekleyip level atlatır; artan XP bir sonraki levele devreder. */
export function addXp(level: number, xp: number, gain: number): { level: number; xp: number } {
  xp += gain;
  while (xp >= xpToNext(level)) {
    xp -= xpToNext(level);
    level++;
  }
  return { level, xp };
}

/** Maçtaki her oyuncunun sonucu */
export function outcomes(mode: Mode, scores: number[], quitter?: number): Outcome[] {
  return scores.map((s, i) => {
    if (i === quitter) return 'quit';
    if (quitter !== undefined) return mode === 'versus' ? 'win' : 'coop';
    if (mode === 'coop') return 'coop';
    const o = scores[1 - i];
    return s > o ? 'win' : s < o ? 'loss' : 'draw';
  });
}
