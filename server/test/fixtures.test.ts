import { readdirSync, readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { Game } from '../src/game/engine.js';

const dir = new URL('../../shared/fixtures/', import.meta.url);

describe('shared fixtures', () => {
  for (const file of readdirSync(dir).filter((f) => f.endsWith('.json'))) {
    it(file, () => {
      const f = JSON.parse(readFileSync(new URL(file, dir), 'utf8'));
      const g = new Game(f.seed, { mode: f.mode, diamondPermille: f.diamondPermille, drillPermille: f.drillPermille });
      for (const s of f.steps) {
        if ('a' in s) g.input(g.activePlayer, s.a);
        else g.advance(s.ms);
      }
      expect({
        board: g.boardString(),
        gems: g.gemString(),
        piece: g.piece,
        pieceIndex: g.pieceIndex,
        queue: g.queue,
        scores: g.scores,
        diamonds: g.diamonds,
        combos: g.combos,
        comboMisses: g.comboMisses,
        lines: g.lines,
        over: g.over,
      }).toEqual(f.expect);
    });
  }
});
