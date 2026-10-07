// Tek telefonla test için rakip bot.
//   npm run bot -- ABC123          → koda göre odaya katılır
//   npm run bot -- --queue coop    → rastgele kuyruğa girer
//   npm run bot -- --room versus   → oda kurar, kodu yazdırır
// Sunucu DEV_AUTH=1 ile çalışmalı.
import WebSocket from 'ws';
import { HEIGHT, WIDTH, drillTargetY } from '../src/game/engine.js';
import { cellsOf, kicksFor, PieceType } from '../src/game/pieces.js';

const BASE = process.env.SERVER ?? 'http://127.0.0.1:8080';
const MOVE_MS = Number(process.env.BOT_MOVE_MS ?? 140);
const args = process.argv.slice(2);

type Piece = { type: PieceType; x: number; y: number; rot: number };
type Board = string[][];

const parse = (s: string): Board =>
  Array.from({ length: HEIGHT }, (_, y) => Array.from({ length: WIDTH }, (_, x) => (s[y * WIDTH + x] === '.' ? '' : s[y * WIDTH + x])));

function fits(b: Board, p: Piece) {
  if (p.type === 'X') return p.x + 1 >= 0 && p.x + 1 < WIDTH && p.y <= drillTargetY(b, p.x + 1);
  return cellsOf(p.type, p.rot).every(([cx, cy]) => {
    const x = p.x + cx, y = p.y + cy;
    return x >= 0 && x < WIDTH && y < HEIGHT && (y < 0 || b[y][x] === '');
  });
}

function rotateCW(b: Board, p: Piece): Piece | undefined {
  const to = (p.rot + 1) % 4;
  for (const [dx, dy] of kicksFor(p.type, p.rot, to)) {
    const n = { ...p, x: p.x + dx, y: p.y + dy, rot: to };
    if (fits(b, n)) return n;
  }
}

let gems: Board = [];

function score(b: Board, p: Piece) {
  while (fits(b, { ...p, y: p.y + 1 })) p = { ...p, y: p.y + 1 };
  const g = b.map((r) => [...r]);
  for (const [cx, cy] of cellsOf(p.type, p.rot)) if (p.y + cy >= 0) g[p.y + cy][p.x + cx] = '#';
  const fullRows = g.map((r, y) => (r.every((c) => c !== '') ? y : -1)).filter((y) => y >= 0);
  const full = fullRows.length;
  const gemRows = fullRows.filter((y) => gems[y]?.some((c) => c !== '')).length;
  let holes = 0, agg = 0, bump = 0, prev = -1;
  for (let x = 0; x < WIDTH; x++) {
    let h = 0, seen = false;
    for (let y = 0; y < HEIGHT; y++) {
      if (g[y][x] !== '') { if (!seen) { h = HEIGHT - y; seen = true; } }
      else if (seen) holes++;
    }
    agg += h;
    if (prev >= 0) bump += Math.abs(h - prev);
    prev = h;
  }
  // Elmaslı satırı silmek çok değerli
  return full * 8 + gemRows * 30 - holes * 4 - agg * 0.5 - bump * 0.4;
}

function plan(b: Board, start: Piece): string[] {
  let best: string[] = ['HD'], bestScore = -Infinity;
  let p: Piece | undefined = start;
  for (let r = 0; r < 4 && p; r++) {
    for (const dir of [-1, 1]) {
      let q: Piece = p, moves: string[] = Array(r).fill('CW');
      for (let i = 0; i <= WIDTH; i++) {
        const s = score(b, q);
        if (s > bestScore) { bestScore = s; best = [...moves, 'HD']; }
        const n = { ...q, x: q.x + dir };
        if (!fits(b, n)) break;
        q = n;
        moves = [...moves, dir < 0 ? 'L' : 'R'];
      }
    }
    p = rotateCW(b, p);
  }
  return best;
}

async function main() {
  const name = `Bot-${Math.floor(Math.random() * 1000)}`;
  const res = await fetch(`${BASE}/auth/dev`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ name }) });
  if (!res.ok) throw new Error(`Giriş başarısız: ${res.status} (sunucu DEV_AUTH=1 ile mi çalışıyor?)`);
  const { token } = await res.json();
  const ws = new WebSocket(`${BASE.replace(/^http/, 'ws')}/ws?token=${token}`);
  const send = (m: object) => ws.send(JSON.stringify(m));
  let you = -1, board: Board = [], seq = 0, playingIdx = -1;

  async function play(piece: Piece & { owner: number }, idx: number) {
    if (piece.owner !== you || playingIdx === idx) return;
    playingIdx = idx;
    for (const a of plan(board, piece)) {
      await new Promise((r) => setTimeout(r, MOVE_MS));
      send({ t: 'input', seq: ++seq, a });
    }
  }

  ws.on('open', () => {
    if (args[0] === '--queue') send({ t: 'queue', mode: args[1] ?? 'versus' });
    else if (args[0] === '--room') send({ t: 'createRoom', mode: args[1] ?? 'versus' });
    else if (args[0]) send({ t: 'joinRoom', code: args[0] });
    else {
      console.log('Kullanım: npm run bot -- <ODAKODU> | --queue [versus|coop] | --room [versus|coop]');
      process.exit(1);
    }
  });
  ws.on('message', (d) => {
    const m = JSON.parse(d.toString());
    switch (m.t) {
      case 'hello': console.log(`${name} bağlandı`); break;
      case 'queued': console.log('Kuyrukta bekliyor...'); break;
      case 'roomCreated': console.log(`Oda kodu: ${m.code}`); break;
      case 'matchStart':
        you = m.you;
        board = parse(m.state.board);
        gems = parse(m.state.gems);
        console.log(`Maç başladı (${m.mode}), bot oyuncu ${you + 1}`);
        play(m.state.piece, m.state.idx);
        break;
      case 'locked':
        board = parse(m.state.board);
        gems = parse(m.state.gems);
        if (m.lock.gems > 0) console.log(`Elmas toplandı: +${m.lock.gems} → ${m.lock.owner === you ? 'bot' : 'rakip'}`);
        play(m.state.piece, m.state.idx);
        break;
      case 'gameOver':
        console.log(`Maç bitti: ${m.reason}, puanlar ${m.scores.join(' - ')}, elmas ${m.diamonds.join(' - ')}`);
        process.exit(0);
      case 'error': console.log(`Hata: ${m.msg}`); if (m.code === 'room_not_found') process.exit(1); break;
    }
  });
  ws.on('close', () => process.exit(0));
}

main().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
