// Motor uyumluluk senaryolarını üretir: shared/fixtures/*.json
// Dart motoru aynı adımları uygulayıp aynı sonucu vermek zorunda.
import { mkdirSync, writeFileSync } from 'node:fs';
import { Action, Game, Mode } from '../src/game/engine.js';
import { Rng } from '../src/game/rng.js';

type Step = { a: Action } | { ms: number };

const ACTIONS: Action[] = ['L', 'R', 'CW', 'CCW', 'SD', 'HD', 'L', 'R', 'CW'];
const outDir = new URL('../../shared/fixtures/', import.meta.url);
mkdirSync(outDir, { recursive: true });

const scenarios: { name: string; seed: number; mode: Mode; diamondPermille: number; drillPermille?: number; steps: number; bot?: boolean }[] = [
  { name: 'versus_short', seed: 1, mode: 'versus', diamondPermille: 30, steps: 120 },
  { name: 'versus_random', seed: 123456, mode: 'versus', diamondPermille: 30, steps: 2000 },
  { name: 'coop_diamonds', seed: 987, mode: 'coop', diamondPermille: 300, steps: 1500 },
  { name: 'versus_bot_lines', seed: 2024, mode: 'versus', diamondPermille: 50, steps: 4000, bot: true },
  { name: 'coop_bot_lines', seed: 77, mode: 'coop', diamondPermille: 50, steps: 4000, bot: true },
  { name: 'versus_drill', seed: 4242, mode: 'versus', diamondPermille: 80, drillPermille: 250, steps: 3000, bot: true },
  { name: 'drill_random', seed: 31337, mode: 'coop', diamondPermille: 80, drillPermille: 300, steps: 1500 },
];

function clone(g: Game): Game {
  const c = Object.assign(Object.create(Game.prototype), g) as any;
  c.board = g.board.map((r) => [...r]);
  c.gems = g.gems.map((r) => [...r]);
  c.piece = { ...g.piece };
  c.queue = g.queue.map((q) => ({ ...q }));
  c.scores = [...g.scores];
  c.diamonds = [...g.diamonds];
  c.combos = [...g.combos];
  c.comboMisses = [...g.comboMisses];
  c.drillRng = Object.assign(Object.create(Rng.prototype), (g as any).drillRng);
  c.bagRng = Object.assign(Object.create(Rng.prototype), (g as any).bagRng);
  c.diamondRng = Object.assign(Object.create(Rng.prototype), (g as any).diamondRng);
  return c;
}

function evaluate(g: Game, cleared: number): number {
  let holes = 0, agg = 0, bump = 0, prev = -1;
  for (let x = 0; x < g.board[0].length; x++) {
    let h = 0, seen = false;
    for (let y = 0; y < g.board.length; y++) {
      if (g.board[y][x] !== '') { if (!seen) { h = g.board.length - y; seen = true; } }
      else if (seen) holes++;
    }
    agg += h;
    if (prev >= 0) bump += Math.abs(h - prev);
    prev = h;
  }
  return cleared * 8 - holes * 4 - agg * 0.5 - bump * 0.4;
}

// Basit bot: tüm döndürme/konumları dener, en iyisinin girdi dizisini döner.
function botPlan(g: Game): Action[] {
  let best: Action[] = ['HD'];
  let bestScore = -Infinity;
  for (let r = 0; r < 4; r++) {
    for (let dx = -6; dx <= 6; dx++) {
      const plan: Action[] = [];
      for (let i = 0; i < r; i++) plan.push('CW');
      for (let i = 0; i < Math.abs(dx); i++) plan.push(dx < 0 ? 'L' : 'R');
      const c = clone(g);
      let valid = true;
      for (const a of plan) if (!c.input(c.activePlayer, a).ok) { valid = false; break; }
      if (!valid) continue;
      const res = c.input(c.activePlayer, 'HD');
      const sc = evaluate(c, res.lock!.cleared) - (res.lock!.gameOver ? 1000 : 0);
      if (sc > bestScore) { bestScore = sc; best = [...plan, 'HD']; }
    }
  }
  return best;
}

for (const s of scenarios) {
  const g = new Game(s.seed, { mode: s.mode, diamondPermille: s.diamondPermille, drillPermille: s.drillPermille });
  const rng = new Rng(s.seed + 17);
  const steps: Step[] = [];
  let plan: Action[] = [];
  for (let i = 0; i < s.steps && !g.over; i++) {
    if (s.bot) {
      if (plan.length === 0) plan = botPlan(g);
      const step: Step = rng.nextInt(10) === 0 ? { ms: 50 + rng.nextInt(200) } : { a: plan.shift()! };
      steps.push(step);
      if ('a' in step) g.input(g.activePlayer, step.a);
      else if (g.advance(step.ms)) plan = [];
      continue;
    }
    const step: Step = rng.nextInt(4) === 0 ? { ms: 50 + rng.nextInt(400) } : { a: ACTIONS[rng.nextInt(ACTIONS.length)] };
    steps.push(step);
    if ('a' in step) g.input(g.activePlayer, step.a);
    else g.advance(step.ms);
  }
  const fixture = {
    seed: s.seed,
    mode: s.mode,
    diamondPermille: s.diamondPermille,
    drillPermille: s.drillPermille ?? 15,
    steps,
    expect: {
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
    },
  };
  writeFileSync(new URL(`${s.name}.json`, outDir), JSON.stringify(fixture) + '\n');
  const drills = steps.length; void drills;
  console.log(`${s.name}: ${steps.length} adım, ${g.lines} satır, parça ${g.pieceIndex}, puan ${g.scores}, elmas ${g.diamonds}, over=${g.over}`);
}
