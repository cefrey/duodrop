#!/usr/bin/env bash
# USB ile bağlı Android telefonda geliştirme:
#  1) sunucuyu başlatır (Google'sız geliştirici girişi açık)
#  2) telefonun 127.0.0.1:8080'ini bilgisayara yönlendirir (adb reverse)
#  3) uygulamayı telefonda çalıştırır (r = hot reload, R = restart, q = çıkış)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export JAVA_HOME="${JAVA_HOME:-$HOME/development/jdk21}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
# Node: sistemde npm yoksa ~/development/node kullanılır
export PATH="$HOME/development/node/bin:$HOME/development/flutter/bin:$ANDROID_HOME/platform-tools:$PATH"

adb get-state >/dev/null 2>&1 || { echo "Telefon görünmüyor: USB hata ayıklamayı aç, kabloyu tak, telefondaki izni onayla. 'adb devices' ile kontrol et."; exit 1; }

# Önceki çalıştırmadan kalan eski sunucu portu tutuyorsa kapat (yoksa eski kod çalışır)
OLD_PID=$(ss -ltnpH 'sport = :8080' 2>/dev/null | grep -oP 'pid=\K[0-9]+' | head -1 || true)
if [ -n "${OLD_PID:-}" ]; then echo "Eski sunucu kapatılıyor (pid $OLD_PID)"; kill "$OLD_PID"; sleep 1; fi

(cd "$ROOT/server" && DEV_AUTH=1 npm start >/tmp/duodrop-server.log 2>&1) &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null || true' EXIT
until curl -fs http://127.0.0.1:8080/health >/dev/null; do sleep 0.3; done
echo "Sunucu hazır (log: /tmp/duodrop-server.log)"

adb reverse tcp:8080 tcp:8080
# Uygulama varsayılan olarak karaokedi.com/duodrop'a bağlanır; burada bilgisayardaki sunucuya yönlendirilir
cd "$ROOT/app" && flutter run --dart-define=SERVER_URL=http://127.0.0.1:8080
