/** X = nadir gelen tek kare "delici": dolu satırların içinden geçip sütundaki en alt boşluğa iner. */
export type PieceType = 'I' | 'O' | 'T' | 'S' | 'Z' | 'J' | 'L' | 'X';
/** 7-bag'deki normal parçalar (X torbada yok, ayrıca rastgele gelir) */
export const PIECE_TYPES: PieceType[] = ['I', 'O', 'T', 'S', 'Z', 'J', 'L'];

type Cells = [number, number][]; // [x, y], y aşağı doğru artar

// Her parça için 4 döndürme durumu (SRS: 0, R, 2, L), bounding box içinde.
const SHAPES: Record<PieceType, Cells[]> = {
  I: [
    [[0, 1], [1, 1], [2, 1], [3, 1]],
    [[2, 0], [2, 1], [2, 2], [2, 3]],
    [[0, 2], [1, 2], [2, 2], [3, 2]],
    [[1, 0], [1, 1], [1, 2], [1, 3]],
  ],
  O: [
    [[1, 0], [2, 0], [1, 1], [2, 1]],
    [[1, 0], [2, 0], [1, 1], [2, 1]],
    [[1, 0], [2, 0], [1, 1], [2, 1]],
    [[1, 0], [2, 0], [1, 1], [2, 1]],
  ],
  T: [
    [[1, 0], [0, 1], [1, 1], [2, 1]],
    [[1, 0], [1, 1], [2, 1], [1, 2]],
    [[0, 1], [1, 1], [2, 1], [1, 2]],
    [[1, 0], [0, 1], [1, 1], [1, 2]],
  ],
  S: [
    [[1, 0], [2, 0], [0, 1], [1, 1]],
    [[1, 0], [1, 1], [2, 1], [2, 2]],
    [[1, 1], [2, 1], [0, 2], [1, 2]],
    [[0, 0], [0, 1], [1, 1], [1, 2]],
  ],
  Z: [
    [[0, 0], [1, 0], [1, 1], [2, 1]],
    [[2, 0], [1, 1], [2, 1], [1, 2]],
    [[0, 1], [1, 1], [1, 2], [2, 2]],
    [[1, 0], [0, 1], [1, 1], [0, 2]],
  ],
  J: [
    [[0, 0], [0, 1], [1, 1], [2, 1]],
    [[1, 0], [2, 0], [1, 1], [1, 2]],
    [[0, 1], [1, 1], [2, 1], [2, 2]],
    [[1, 0], [1, 1], [0, 2], [1, 2]],
  ],
  X: [[[1, 0]], [[1, 0]], [[1, 0]], [[1, 0]]],
  L: [
    [[2, 0], [0, 1], [1, 1], [2, 1]],
    [[1, 0], [1, 1], [1, 2], [2, 2]],
    [[0, 1], [1, 1], [2, 1], [0, 2]],
    [[0, 0], [1, 0], [1, 1], [1, 2]],
  ],
};

export function cellsOf(type: PieceType, rot: number): Cells {
  return SHAPES[type][((rot % 4) + 4) % 4];
}

// SRS duvar tekmeleri, [dx, dy] (y aşağı pozitif). Anahtar: "from>to".
const KICKS_JLSTZ: Record<string, Cells> = {
  '0>1': [[0, 0], [-1, 0], [-1, -1], [0, 2], [-1, 2]],
  '1>0': [[0, 0], [1, 0], [1, 1], [0, -2], [1, -2]],
  '1>2': [[0, 0], [1, 0], [1, 1], [0, -2], [1, -2]],
  '2>1': [[0, 0], [-1, 0], [-1, -1], [0, 2], [-1, 2]],
  '2>3': [[0, 0], [1, 0], [1, -1], [0, 2], [1, 2]],
  '3>2': [[0, 0], [-1, 0], [-1, 1], [0, -2], [-1, -2]],
  '3>0': [[0, 0], [-1, 0], [-1, 1], [0, -2], [-1, -2]],
  '0>3': [[0, 0], [1, 0], [1, -1], [0, 2], [1, 2]],
};
const KICKS_I: Record<string, Cells> = {
  '0>1': [[0, 0], [-2, 0], [1, 0], [-2, 1], [1, -2]],
  '1>0': [[0, 0], [2, 0], [-1, 0], [2, -1], [-1, 2]],
  '1>2': [[0, 0], [-1, 0], [2, 0], [-1, -2], [2, 1]],
  '2>1': [[0, 0], [1, 0], [-2, 0], [1, 2], [-2, -1]],
  '2>3': [[0, 0], [2, 0], [-1, 0], [2, -1], [-1, 2]],
  '3>2': [[0, 0], [-2, 0], [1, 0], [-2, 1], [1, -2]],
  '3>0': [[0, 0], [1, 0], [-2, 0], [1, 2], [-2, -1]],
  '0>3': [[0, 0], [-1, 0], [2, 0], [-1, -2], [2, 1]],
};

export function kicksFor(type: PieceType, from: number, to: number): Cells {
  if (type === 'O') return [[0, 0]];
  if (type === 'X') return []; // döndürülemez
  const table = type === 'I' ? KICKS_I : KICKS_JLSTZ;
  return table[`${from}>${to}`];
}

/**
 * Elmaslı karenin konumu. k = rot 0 tablosundaki kare sırası (0-3).
 * Dönüşte kare kimliği korunsun diye rot 0'dan geometrik döndürme yapılır
 * (n×n kutuda saat yönü: (x, y) → (n-1-y, x)); tablolar bununla birebir uyumludur.
 */
export function gemCellOf(type: PieceType, rot: number, k: number): [number, number] {
  let [x, y] = SHAPES[type][0][k];
  const turns = ((rot % 4) + 4) % 4;
  if (type === 'X') return [x, y];
  if (type === 'O') {
    // Kare şekil değişmez ama elmas karenin içinde saat yönünde döner (2×2 kutu x=1'den başlar)
    for (let i = 0; i < turns; i++) [x, y] = [1 + (1 - y), x - 1];
    return [x, y];
  }
  const n = type === 'I' ? 4 : 3;
  for (let i = 0; i < turns; i++) [x, y] = [n - 1 - y, x];
  return [x, y];
}
