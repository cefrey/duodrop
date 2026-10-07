import { describe, expect, it } from 'vitest';
import { Game, HEIGHT, HIDDEN_ROWS, WIDTH } from '../src/game/engine.js';
import { cellsOf, gemCellOf } from '../src/game/pieces.js';

describe('Game', () => {
  it('aynı seed aynı parça sırasını üretir', () => {
    const a = new Game(42, { mode: 'versus' });
    const b = new Game(42, { mode: 'versus' });
    expect(a.queue).toEqual(b.queue);
    expect(a.piece).toEqual(b.piece);
  });

  it('7-bag: ilk 7 parça birbirinden farklı', () => {
    const g = new Game(7, { mode: 'versus' });
    const first7 = [g.piece.type, ...g.queue.slice(0, 6).map((q) => q.type)];
    expect(new Set(first7).size).toBe(7);
  });

  it('yeni parça doğduğu anda tamamen görünür alanda (ve en üst satırda)', () => {
    const seen = new Set<string>();
    for (let seed = 1; seed < 40; seed++) {
      const g = new Game(seed, { mode: 'versus', drillPermille: 200 });
      for (let i = 0; i < 20 && !g.over; i++) {
        const ys = cellsOf(g.piece.type, g.piece.rot).map(([, cy]) => g.piece.y + cy);
        expect(Math.min(...ys)).toBe(HIDDEN_ROWS);
        seen.add(g.piece.type);
        g.input(g.activePlayer, 'HD');
      }
    }
    expect(seen.size).toBe(8); // 7 normal parça + delici
  });

  it('parçalar sırayla oyunculara geçer', () => {
    const g = new Game(1, { mode: 'versus' });
    expect(g.activePlayer).toBe(0);
    expect(g.piece.owner).toBe(0);
    g.input(0, 'HD');
    expect(g.activePlayer).toBe(1);
    expect(g.piece.owner).toBe(1);
    g.input(1, 'HD');
    expect(g.activePlayer).toBe(0);
  });

  it('sırası olmayan oyuncunun girdisi reddedilir', () => {
    const g = new Game(1, { mode: 'versus' });
    const x = g.piece.x;
    expect(g.input(1, 'L').ok).toBe(false);
    expect(g.piece.x).toBe(x);
  });

  it('satırı tamamlayan oyuncu puanı alır (rekabet)', () => {
    const g = new Game(3, { mode: 'versus' });
    // en alt satırı bir boşluk hariç doldur; boşluğu tek hücrelik dikey I ile kapatacağız
    for (let x = 0; x < WIDTH; x++) if (x !== 0) g.board[HEIGHT - 1][x] = 'O';
    forcePiece(g, 'I');
    // I'yi dikey çevir (CCW => rot 3, sütun x+1) ve en sola it
    g.input(g.activePlayer, 'CCW');
    while (g.input(g.activePlayer, 'L').ok);
    const owner = g.activePlayer;
    const before = g.scores[owner];
    const res = g.input(owner, 'HD');
    expect(res.lock?.cleared).toBe(1);
    expect(res.lock?.owner).toBe(owner);
    expect(g.scores[owner] - before).toBe(10);
    expect(g.scores[1 - owner]).toBe(0);
  });

  it('elmaslı parçayı yerleştirmek elmas kazandırmaz, elmas tahtaya yerleşir', () => {
    const g = new Game(5, { mode: 'versus' });
    g.piece = { ...g.piece, type: 'T', diamond: true, gemCell: 0, rot: 0, x: 3, y: 0 };
    const res = g.input(g.activePlayer, 'HD');
    expect(res.lock).toMatchObject({ diamondPlaced: true, gems: 0 });
    expect(g.diamonds).toEqual([0, 0]);
    // T rot0 kare 0 = (1,0) → tepe kare; T en alta indi: y = HEIGHT-2
    expect(g.gems[HEIGHT - 2][4]).toBe(1);
    expect(g.gemString().split('*').length - 1).toBe(1);
  });

  it('elmaslı karenin satırını silen oyuncu elması alır', () => {
    const g = new Game(5, { mode: 'versus' });
    // Oyuncu 0: elmaslı I yatay, elmas en sağdaki karede (kare 3 → x=6), en alt satıra
    g.piece = { ...g.piece, type: 'I', diamond: true, gemCell: 3, rot: 0, x: 3, y: 0 };
    g.input(0, 'HD');
    expect(g.gems[HEIGHT - 1][6]).toBe(1);
    // Satırın kalanını doldur, son boşluk x=0 kalsın
    for (let x = 1; x < WIDTH; x++) if (g.board[HEIGHT - 1][x] === '') g.board[HEIGHT - 1][x] = 'O';
    // Oyuncu 1: dikey I ile x=0'ı kapatıp satırı siler
    g.piece = { ...g.piece, type: 'I', diamond: false, rot: 0, x: 3, y: 0 };
    g.input(1, 'CCW');
    while (g.input(1, 'L').ok);
    const res = g.input(1, 'HD');
    expect(res.lock).toMatchObject({ owner: 1, cleared: 1, gems: 1 });
    // Patlama animasyonu için: silinen satır ve silinmeden önceki tahta
    expect(res.lock!.rows).toEqual([HEIGHT - 1]);
    expect(res.lock!.preBoard!.slice((HEIGHT - 1) * WIDTH)).not.toContain('.');
    expect(res.lock!.preGems!.slice((HEIGHT - 1) * WIDTH)).toContain('*');
    expect(g.diamonds).toEqual([0, 1]);
    expect(g.gemString()).not.toContain('*');
  });

  it('elmaslı kare olmayan satırı silmek elmas vermez, elmas tahtada kalır', () => {
    const g = new Game(5, { mode: 'versus' });
    // Dikey I, elmas en üst karede (kare 0 = yatayda en sol → saat yönünde dönünce en üst)
    g.piece = { ...g.piece, type: 'I', diamond: true, gemCell: 0, rot: 0, x: 3, y: 0 };
    g.input(0, 'CW');
    g.input(0, 'HD');
    const gy = g.gems.findIndex((r) => r.includes(1));
    expect(gy).toBe(HEIGHT - 4); // en üst kare
    for (let x = 0; x < WIDTH; x++) if (g.board[HEIGHT - 1][x] === '') g.board[HEIGHT - 1][x] = 'O';
    g.board[HEIGHT - 1][WIDTH - 1] = '';
    g.piece = { ...g.piece, type: 'I', diamond: false, rot: 0, x: 3, y: 0 };
    g.input(1, 'CW');
    while (g.input(1, 'R').ok);
    const res = g.input(1, 'HD');
    expect(res.lock?.cleared).toBe(1);
    expect(res.lock?.gems).toBe(0);
    expect(g.diamonds).toEqual([0, 0]);
    // elmas bir satır aşağı kaydı ama duruyor
    expect(g.gems[HEIGHT - 3].includes(1)).toBe(true);
  });

  it('kare (O) parçada elmas her dönüşte bir sonraki kareye geçer', () => {
    // rot0 kare 0 = sol üst (1,0). Saat yönü: sağ üst → sağ alt → sol alt → sol üst
    const path = [0, 1, 2, 3].map((rot) => gemCellOf('O', rot, 0).join(','));
    expect(path).toEqual(['1,0', '2,0', '2,1', '1,1']);
    // Oyunda da: CW iki kez → elmas sağ altta
    const g = new Game(5, { mode: 'versus' });
    g.piece = { ...g.piece, type: 'O', diamond: true, gemCell: 0, rot: 0 };
    expect(g.input(0, 'CW').ok).toBe(true);
    g.input(0, 'CW');
    g.input(0, 'HD');
    const gy = g.gems.findIndex((r) => r.includes(1));
    const gx = g.gems[gy].indexOf(1);
    expect(gy).toBe(HEIGHT - 1); // alt sıra
    expect(g.board[gy][gx - 1]).not.toBe(''); // solunda karenin diğer alt hücresi var
    expect(g.board[gy - 1][gx]).not.toBe(''); // üstünde karenin sağ üst hücresi var
  });

  it('elmaslı kare parça dönünce aynı karede kalır', () => {
    // T: kare 0 = tepe çıkıntı. Her rotasyonda gemCellOf, tablodaki hücrelerden biri olmalı
    // ve "çıkıntı" (komşusu tek olan merkez dışı kare) olmaya devam etmeli
    for (let rot = 0; rot < 4; rot++) {
      const [x, y] = gemCellOf('T', rot, 0);
      const cells = cellsOf('T', rot);
      expect(cells.some(([cx, cy]) => cx === x && cy === y)).toBe(true);
      expect([x, y]).not.toEqual([1, 1]); // merkez değil
    }
    for (const t of ['I', 'O', 'T', 'S', 'Z', 'J', 'L'] as const) {
      for (let k = 0; k < 4; k++) {
        for (let rot = 0; rot < 4; rot++) {
          const [x, y] = gemCellOf(t, rot, k);
          expect(cellsOf(t, rot).some(([cx, cy]) => cx === x && cy === y)).toBe(true);
        }
      }
    }
  });

  it('kombo: üst üste silmeler puanı katlar, 1 kaçırma seriyi bozmaz, 2 kaçırma bitirir', () => {
    const g = new Game(3, { mode: 'versus' });
    const reset = () => g.board.forEach((r) => r.fill(''));
    // En alt satırı x=0 hariç doldur, dikey I ile sil (1 satır)
    const clearWithI = (player: 0 | 1) => {
      reset();
      for (let x = 1; x < WIDTH; x++) g.board[HEIGHT - 1][x] = 'O';
      g.piece = { ...g.piece, type: 'I', rot: 0, x: 3, y: 0, diamond: false };
      g.input(player, 'CCW');
      while (g.input(player, 'L').ok);
      return g.input(player, 'HD').lock!;
    };
    const dropNoClear = (player: 0 | 1) => {
      reset();
      g.piece = { ...g.piece, type: 'O', rot: 0, x: 6, y: 0, diamond: false };
      return g.input(player, 'HD').lock!;
    };
    expect(clearWithI(0)).toMatchObject({ combo: 1, points: 10 });
    dropNoClear(1); // rakibin parçası 0'ın serisini etkilemez
    expect(clearWithI(0)).toMatchObject({ combo: 2, points: 20 });
    dropNoClear(1);
    expect(clearWithI(0)).toMatchObject({ combo: 3, points: 40 });
    dropNoClear(1);
    expect(dropNoClear(0)).toMatchObject({ combo: 3, points: 0 }); // 1. kaçırma: seri sürüyor
    dropNoClear(1);
    expect(clearWithI(0)).toMatchObject({ combo: 4, points: 80 });
    dropNoClear(1);
    dropNoClear(0);
    dropNoClear(1);
    expect(dropNoClear(0)).toMatchObject({ combo: 0 }); // 2. üst üste kaçırma: seri bitti
    dropNoClear(1);
    expect(clearWithI(0)).toMatchObject({ combo: 1, points: 10 });
  });

  it('kombo çarpanı x32 de tavan yapar', () => {
    const g = new Game(3, { mode: 'versus' });
    g.combos[0] = 9; // sonraki silme 10. kombo → çarpan tavanı 32
    g.board.forEach((r) => r.fill(''));
    for (let x = 1; x < WIDTH; x++) g.board[HEIGHT - 1][x] = 'O';
    g.piece = { ...g.piece, type: 'I', rot: 0, x: 3, y: 0, diamond: false };
    g.input(0, 'CCW');
    while (g.input(0, 'L').ok);
    expect(g.input(0, 'HD').lock).toMatchObject({ combo: 10, points: 10 * 32 });
  });

  it('elmas parçayla birlikte döner: I ucundaki elmas dikeyde üste ya da alta geçer', () => {
    // Yatay I, elmas en sol karede (kare 0). Saat yönü: üst uç; ters yön: alt uç.
    const place = (dir: 'CW' | 'CCW') => {
      const g = new Game(5, { mode: 'versus' });
      g.piece = { ...g.piece, type: 'I', diamond: true, gemCell: 0, rot: 0, x: 3, y: 0 };
      g.input(0, dir);
      g.input(0, 'HD');
      return g.gems.findIndex((r) => r.includes(1));
    };
    expect(place('CW')).toBe(HEIGHT - 4); // en üst satır: silmesi zor (savunma)
    expect(place('CCW')).toBe(HEIGHT - 1); // en alt satır: silmesi kolay (hücum)
  });

  it('oyun parça sayısıyla hızlanır (level yok)', () => {
    const g = new Game(1, { mode: 'versus' });
    const speeds = [0, 24, 25, 200, 5000].map((n) => ((g.pieceIndex = n), g.gravityMs));
    expect(speeds).toEqual([1000, 1000, 920, 513, 100]);
  });

  it('delici tek kare dolu satırların içinden geçip sütundaki en alt boşluğa iner', () => {
    const g = new Game(7, { mode: 'versus' });
    // Sütun 4'te 3 satır altta gömülü bir boşluk: y=21 boş, y=18..20 dolu
    for (let y = 18; y < HEIGHT; y++) for (let x = 0; x < WIDTH; x++) g.board[y][x] = 'O';
    for (let y = 18; y < 21; y++) g.board[y][9] = ''; // üstteki satırlar tamamlanmasın
    g.board[21][4] = '';
    g.piece = { type: 'X', diamond: false, gemCell: 0, rot: 0, x: 3, y: 0, owner: 0 }; // hücre x=4
    expect(g.input(0, 'CW').ok).toBe(false); // döndürülemez
    const res = g.input(0, 'HD');
    // Sadece en alt satır tamamlandı ve silindi; yerine eski y=20 satırı indi
    expect(res.lock).toMatchObject({ cleared: 1, points: 10 });
    expect(g.board[21][9]).toBe('');
    expect(g.board[21][4]).toBe('O');
  });

  it('delici: boşluk yoksa yığının üstüne iner; tamamen dolu sütuna kayamaz', () => {
    const g = new Game(7, { mode: 'versus' });
    for (let y = 2; y < HEIGHT; y++) g.board[y][5] = 'O'; // sütun 5 neredeyse dolu (y 0-1 boş)
    for (let y = 0; y < HEIGHT; y++) g.board[y][6] = 'O'; // sütun 6 tamamen dolu
    g.piece = { type: 'X', diamond: false, gemCell: 0, rot: 0, x: 4, y: 0, owner: 0 }; // hücre x=5
    expect(g.input(0, 'R').ok).toBe(false);
    g.input(0, 'HD');
    expect(g.board[1][5]).toBe('X');
  });

  it('delici yerçekimiyle de dolu karelerin içinden düşer', () => {
    const g = new Game(7, { mode: 'versus' });
    for (let y = 10; y < HEIGHT - 1; y++) g.board[y][4] = 'O';
    g.piece = { type: 'X', diamond: true, gemCell: 0, rot: 0, x: 3, y: 0, owner: 0 };
    let lock;
    for (let t = 0; t < 60_000 && !lock; t += 50) lock = g.advance(50);
    expect(lock?.diamondPlaced).toBe(true);
    expect(g.board[HEIGHT - 1][4]).toBe('X');
    expect(g.gems[HEIGHT - 1][4]).toBe(1);
  });

  it('delici parçalar nadiren ve 7-bag dışında gelir', () => {
    const g = new Game(11, { mode: 'versus', drillPermille: 15 });
    let x = 0, n = 0;
    for (let i = 0; i < 3000; i++) {
      g.queue.length = 0;
      (g as any).fillQueue();
      n += g.queue.length;
      x += g.queue.filter((q) => q.type === 'X').length;
      // Delici her zaman elmas (elmas joker)
      expect(g.queue.filter((q) => q.type === 'X').every((q) => q.diamond)).toBe(true);
    }
    expect(x / n).toBeGreaterThan(0.01);
    expect(x / n).toBeLessThan(0.02);
  });

  it('sert/yumuşak düşürme puan vermez', () => {
    const g = new Game(1, { mode: 'versus' });
    g.input(0, 'SD');
    g.input(0, 'HD');
    expect(g.scores).toEqual([0, 0]);
  });

  it('elmas oranı yaklaşık ayarlanan değerde', () => {
    const g = new Game(9, { mode: 'versus', diamondPermille: 100 });
    let d = 0;
    for (let i = 0; i < 2000; i++) {
      g.queue.length = 0;
      (g as any).fillQueue();
      d += g.queue.filter((q) => q.diamond).length;
    }
    const total = 2000 * 7;
    expect(d / total).toBeGreaterThan(0.08);
    expect(d / total).toBeLessThan(0.12);
  });

  it('işbirliğinde toplam puan ve elmas paylaşılır', () => {
    const g = new Game(1, { mode: 'coop' });
    g.scores[0] = 300;
    g.scores[1] = 200;
    g.diamonds[0] = 1;
    g.diamonds[1] = 2;
    expect(g.finalRewards()).toEqual([
      { score: 500, diamonds: 3 },
      { score: 500, diamonds: 3 },
    ]);
  });

  it('rekabette herkes kendi kazancını alır', () => {
    const g = new Game(1, { mode: 'versus' });
    g.scores[0] = 300;
    g.scores[1] = 200;
    g.diamonds[1] = 2;
    expect(g.finalRewards()).toEqual([
      { score: 300, diamonds: 0 },
      { score: 200, diamonds: 2 },
    ]);
  });

  it('yerçekimi ve kilit gecikmesi parçayı kilitler', () => {
    const g = new Game(1, { mode: 'versus' });
    let lock;
    for (let t = 0; t < 60_000 && !lock; t += 50) lock = g.advance(50);
    expect(lock).toBeDefined();
    expect(g.pieceIndex).toBe(1);
  });

  it('tahta taşınca oyun biter', () => {
    const g = new Game(1, { mode: 'versus' });
    for (let i = 0; i < 200 && !g.over; i++) g.input(g.activePlayer, 'HD');
    expect(g.over).toBe(true);
  });
});

function forcePiece(g: Game, type: 'I') {
  g.piece = { ...g.piece, type, rot: 0, x: 3, y: 0 };
}
