# DuoDrop

Android + iOS, iki oyunculu online Tetris. İki oyuncu **aynı tahtada** oynar ve parçaları **sırayla** yerleştirir. Bazen elmaslı bir parça gelir; onu yerleştiren oyuncu elmas kazanır.

| Klasör | İçerik |
|---|---|
| `server/` | Node.js + TypeScript sunucu: yetkili oyun motoru, eşleştirme, WebSocket |
| `app/` | Flutter uygulaması |
| `shared/` | Mesaj protokolü (`protocol.md`) ve iki motorun ortak test senaryoları (`fixtures/`) |

## Yeni bilgisayarda kurulum
1. Depoyu indir: `git clone https://github.com/cefrey/duodrop.git && cd duodrop`
2. **Node.js 22+** kur, sonra: `cd server && npm install`
3. **Flutter (stable)** kur: https://docs.flutter.dev/get-started/install
   - Android için: Android Studio (veya sadece Android SDK komut satırı araçları) + JDK 17/21
   - `flutter doctor` hepsini kontrol eder; eksik lisanslar için `flutter doctor --android-licenses`
4. `cd app && flutter pub get`
5. Testler: `cd server && npm test` ve `cd app && flutter test`

Linux'ta bu bilgisayardaki kurulum: Flutter `~/development/flutter`, JDK `~/development/jdk21`, Android SDK `~/Android/Sdk`,
Node + npm `~/development/node` (sistemde npm yoksa), cloudflared `~/development/bin/cloudflared`
(`scripts/dev-phone.sh` bu yolları varsayılan olarak kullanır, farklıysa `JAVA_HOME` / `ANDROID_HOME` ayarla).
Windows'ta `dev-phone.sh` yerine elle: `cd server && set DEV_AUTH=1 && npm start`, ikinci terminalde
`adb reverse tcp:8080 tcp:8080` ve `cd app && flutter run`.

## Telefonda çalıştırma (USB)
1. Telefonda: Ayarlar → Telefon hakkında → "Derleme numarası"na 7 kez dokun → Geliştirici seçenekleri → **USB hata ayıklama** açık.
2. Kabloyu tak, telefonda çıkan "USB hata ayıklamaya izin ver" sorusunu onayla.
3. `./scripts/dev-phone.sh`

Girişte bir isim yaz. Script uygulamayı `--dart-define=SERVER_URL=http://127.0.0.1:8080` ile çalıştırır (adb reverse ile bilgisayara gider);
normal derlemeler (`flutter build apk`) her zaman `https://karaokedi.com/duodrop`'a bağlanır, kullanıcı adres girmez.
İki kişiyle denemek için: Android emülatörü ya da ikinci bir telefon. Tek telefonla denerken diğer oyuncuyu `server/scripts/bot.ts` oynatır.

## Testler
```
cd server && npm test        # motor, fixture'lar, eşleştirici, maç, uçtan uca
cd app && flutter test       # Dart motoru (aynı fixture'lar), ekranlar
```
Motor değişirse: `cd server && npm run fixtures` ile senaryoları yeniden üret; iki motor da geçmeli.

## Yayın (karaokedi.com/duodrop)
Sunucu cPanel → Node.js'te `/home/karaoked/duodrop_app` klasöründe, başlangıç dosyası `app.cjs` (`dist/src/index.js`'i açar).
Ortam değişkenleri: `JWT_SECRET`, `DEV_AUTH=1`, `BASE_PATH=/duodrop`.
Hosting WebSocket'i iletmiyor; uygulama bunu fark edip HTTP yoklamaya (`/rt/*`) geçer.

Güncellemek için: `cd server && npx tsc -p .`, `dist/src` klasörünü zip'leyip uygulama klasörüne yükle ve aç,
cPanel'de uygulamayı yeniden başlat. `package.json` değiştiyse "Run NPM Install".
