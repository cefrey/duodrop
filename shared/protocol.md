# DuoDrop WebSocket protokolü (v1)

Bağlantı: `wss://<host>/ws?token=<JWT>`. JWT, `POST /auth/google` (veya geliştirmede `POST /auth/dev`, IP başına dakikada 20) ile alınır.
Her mesaj tek bir JSON nesnesidir, `t` alanı mesaj tipidir.

### HTTP yoklama (WebSocket geçmezse)
Paylaşımlı hosting'ler WebSocket'i iletmeyebilir. Aynı mesajlar HTTP üzerinden de taşınır:
- `POST /rt/open` (`Authorization: Bearer <JWT>`) → `{ sid }`. Hub için yeni bir bağlantı gibidir.
- `POST /rt/poll` (`x-sid`) → `{ msgs: [...] }`: biriken sunucu mesajları; yoksa en fazla 20 sn bekler. `410`: bağlantı kapandı.
- `POST /rt/send` (`x-sid`, gövde `{ msgs: [...] }`, en fazla 50) → `204`. Mesajlar sırayla gönderilmeli.
- 15 sn yoklama gelmezse bağlantı kopmuş sayılır.

Sunucu alt yolda yayınlanıyorsa (`BASE_PATH=/duodrop`) bütün yollar o önekle de çalışır: `https://karaokedi.com/duodrop/rt/open`.

## Tahta gösterimi
- Tahta `11 x 22` (üstteki 2 satır gizli; görünür alan 11×20). `board` alanı 242 karakterlik bir dizgedir, satır satır yukarıdan aşağıya.
- `.` boş hücredir. Büyük harf (`IOTSZJL`) oyuncu 0'ın, küçük harf oyuncu 1'in yerleştirdiği hücredir.
- `gems` alanı aynı boyutta bir dizgedir: `*` o karede elmas var, `.` yok.
- Parça: `{ type, x, y, rot, owner, diamond, gemCell }`. Hücre konumları `pieces.ts` / `pieces.dart` tablosundan hesaplanır. `gemCell` (0-3) elmaslı karenin rot 0 tablosundaki sırasıdır; döndürülmüş konumu `gemCellOf(type, rot, gemCell)` verir.

## İstemci → Sunucu
| t | alanlar | açıklama |
|---|---|---|
| `queue` | `mode: 'versus'\|'coop'` | rastgele eşleşme kuyruğuna gir (level'a yakın olan önce) |
| `cancelQueue` | | kuyruktan çık |
| `createRoom` | `mode` | özel oda aç, yanıtta 6 haneli `code` gelir |
| `joinRoom` | `code` | koda göre odaya katıl |
| `input` | `seq: number, a: 'L'\|'R'\|'CW'\|'CCW'\|'SD'\|'HD'` | yalnızca sırası gelen oyuncu gönderebilir |
| `leave` | | maçtan/odadan çık (rekabette hükmen kaybeder) |
| `ping` | | |
| `friends` | | arkadaş listesini iste |
| `friendAdd` | `code` veya `userId` | arkadaşlık isteği (kod `DD-XXXXXX`, büyük/küçük harf ve tire önemsiz). Karşı taraf zaten istek göndermişse doğrudan arkadaş olunur |
| `friendRespond` | `userId, accept` | gelen isteği kabul/ret |
| `friendRemove` | `userId` | arkadaşlıktan çıkar / gönderilen isteği geri çek |
| `block` | `userId` | engelle (arkadaşlığı ve davetleri siler, yeni istek gelemez) |
| `invite` | `userId, mode` | çevrimiçi ve maçta olmayan **arkadaşı** maça davet et (tek bekleyen davet; 30 sn geçerli) |
| `inviteRespond` | `id, accept` | gelen daveti kabul/ret; kabulde maç başlar |
| `inviteCancel` | | gönderilen daveti iptal et |

## Sunucu → İstemci
| t | alanlar | açıklama |
|---|---|---|
| `hello` | `user` | bağlantı kabul edildi |
| `queued` | `mode` | |
| `roomCreated` | `code, mode` | |
| `matchStart` | `matchId, mode, you: 0\|1, players[2], state` | `state` = tam durum (aşağıda) |
| `ack` | `seq, ok, piece` | aktif oyuncuya; `ok=false` ise istemci `piece`'e geri döner |
| `piece` | `piece, idx` | parça hareket etti (girdi veya yerçekimi); her iki oyuncuya |
| `locked` | `state, lock` | parça kilitlendi; `lock = { owner, cleared, points, diamondPlaced, gems, combo, rows, preBoard?, preGems?, gameOver }` (`gems`: bu kilitlenmede toplanan elmas; `rows`: silinen satırların silinmeden önceki indeksleri; `preBoard`/`preGems`: satır silindiyse parça yerleşmiş ama satırlar henüz silinmemiş tahta, patlama animasyonu için) |
| `opponent` | `connected: boolean` | rakibin bağlantı durumu |
| `gameOver` | `reason, quitter?, you, rewards[2], scores, diamonds` | `reason`: `topout` \| `abandon` \| `leave`; `quitter`: terk eden / dönmeyen oyuncu (0\|1); `you`: alıcının oyuncu numarası |
| `progress` | `outcome, xpGained, diamondsGained, levelBefore, user` | maç sonucu kalıcı kaydedildi; `outcome`: `win` \| `loss` \| `draw` \| `coop` \| `quit`; `user` güncel profil (level, xp, xpNext, diamonds, games, wins, bestScore). XP = 20 + puan/20 + bonus (galibiyet 30, berabere/coop 15), terk eden 0. Sonraki level için 100·level^1.5 XP |
| `friends` | `friendCode, friends[], incoming[], outgoing[], recent[]` | bağlanınca ve her değişiklikte gelir. Öğe: `{ id, name, level }`; `friends`/`recent` öğelerinde `status: online\|playing\|offline`, `recent`'te `relation: friends\|outgoing\|incoming\|none` |
| `presence` | `userId, status` | bir arkadaşın çevrimiçi durumu değişti |
| `friendResult` | `result, msg, name?` | `friendAdd` sonucu: `sent` \| `accepted` \| `already` \| `blocked` \| `self` \| `limit` \| `not_found` |
| `friendRequest` | `from` | yeni arkadaşlık isteği geldi |
| `invite` | `id, from, mode, ttlMs` | maç daveti geldi |
| `inviteSent` | `id, to, mode, ttlMs` | davet gönderildi, cevap bekleniyor |
| `inviteEnded` | `id, reason` | `accepted` \| `declined` \| `cancelled` \| `expired` \| `unavailable` |
| `error` | `code, msg` | `replaced`: aynı hesap başka cihazdan bağlandı, bu bağlantı 4001 koduyla kapatılır. `rate_limited`: bağlantı başına saniyede 40 mesaj, `friendAdd` dakikada 10 |
| `pong` | | |

`state`: `{ board, gems, piece, idx, active, queue, scores, diamonds, combos, lines, gravityMs }`

## Kurallar
- Parça `idx` için aktif oyuncu `idx % 2`.
- Puan: tek seferde silinen satır sayısına göre 10 / 30 / 60 / 100 × kombo çarpanı 2^(kombo-1) (en fazla x32). Düşürme puan vermez. Maç içinde level yoktur: oyun her 25 parçada bir ~%8 hızlanır (en sonda 10 kat). Level yalnızca oyuncu profilinde, tecrübeyle artar.
- Kombo: her oyuncunun kendi serisi. Oyuncunun parçası satır silerse serisi 1 artar. Seri sürerken oyuncu üst üste 2 elinde satır silemezse seri 0'a döner (tek kaçırma seriyi bozmaz). Rakibin parçaları seriyi etkilemez.
- Delici tek kare (`type: 'X'`): ~%1,5 olasılıkla rastgele gelir (7-bag dışında). Dolu karelerin içinden geçer ve sütundaki en alttaki boş kareye iner; döndürülemez, tamamen dolu sütuna kaydırılamaz. Her zaman elmastır ("elmas joker"): kapattığı satırı silen elması alır.
- Elmaslı kare parçayla birlikte döner; oyuncu elması kolay silinecek satıra (hücum) ya da rakibin zor tamamlayacağı satıra (savunma) koyabilir.
- Elmaslı parçada elmas rastgele seçilmiş **tek bir karededir**. Parça yerleşince elmas tahtada kalır; yerleştirene bir şey kazandırmaz.
- Elmaslı karenin bulunduğu satırı silen oyuncu (o satırı tamamlayan parçayı koyan) elması alır. Maç bitince tahtada kalan elmaslar kimseye gitmez.
- Rekabet (`versus`): satırı tamamlayan parçayı yerleştiren oyuncu puanı ve o satırlardaki elmasları alır.
- İşbirliği (`coop`): maç sonunda iki oyuncu da toplam puanı ve toplam elması alır.
- Bağlantı koparsa 15 sn yeniden bağlanma süresi vardır. Bu sürede kopan oyuncunun parçaları yerçekimiyle düşer. Süre dolarsa maç `abandon` ile biter.
