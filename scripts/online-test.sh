#!/usr/bin/env bash
# Başka biriyle internet üzerinden test:
#  1) sunucuyu başlatır (Google'sız geliştirici girişi açık)
#  2) Cloudflare geçici tüneli ile internete açar (hesap gerekmez, adres her seferinde değişir)
#  3) uygulamadaki "Sunucu adresi" alanına yazılacak https adresini yazdırır
# Ctrl+C ile ikisi de kapanır.
set -euo pipefail
# Türkçe yerel ayarda grep'in [a-z] aralıkları beklenmedik davranıyor; adres bulunamıyordu
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Node: sistemde npm yoksa ~/development/node kullanılır
export PATH="$HOME/development/node/bin:$PATH"
CLOUDFLARED="${CLOUDFLARED:-$HOME/development/bin/cloudflared}"
LOG=/tmp/duodrop-server.log
TUNNEL_LOG=/tmp/duodrop-tunnel.log

[ -x "$CLOUDFLARED" ] || { echo "cloudflared bulunamadı: $CLOUDFLARED"; exit 1; }

OLD_PID=$(ss -ltnpH 'sport = :8080' 2>/dev/null | grep -oP 'pid=\K[0-9]+' | head -1 || true)
if [ -n "${OLD_PID:-}" ]; then echo "Eski sunucu kapatılıyor (pid $OLD_PID)"; kill "$OLD_PID"; sleep 1; fi

(cd "$ROOT/server" && DEV_AUTH=1 npm start >"$LOG" 2>&1) &
SERVER_PID=$!
"$CLOUDFLARED" tunnel --no-autoupdate --url http://127.0.0.1:8080 >"$TUNNEL_LOG" 2>&1 &
TUNNEL_PID=$!
trap 'kill $SERVER_PID $TUNNEL_PID 2>/dev/null || true' EXIT

until curl -fs http://127.0.0.1:8080/health >/dev/null; do sleep 0.3; done
echo "Sunucu hazır (log: $LOG)"

# Tünel önce bağlantı testleri yapar; adres bazen 30+ sn sonra gelir
echo "Tünel açılıyor (en fazla 2 dk)..."
URL=""
for _ in $(seq 1 240); do
  URL=$(grep -oE 'https://[a-zA-Z0-9.-]+\.trycloudflare\.com' "$TUNNEL_LOG" | grep -v '//api\.' | head -1 || true)
  [ -n "$URL" ] && break
  kill -0 "$TUNNEL_PID" 2>/dev/null || break
  sleep 0.5
done
[ -n "$URL" ] || { echo "Tünel açılamadı. Son satırlar ($TUNNEL_LOG):"; tail -n 15 "$TUNNEL_LOG"; exit 1; }

echo
echo "=============================================="
echo "  Sunucu adresi:  $URL"
echo "=============================================="
echo "Uygulama sunucu adresini derlemeden alır; bu sunucuya bağlanan bir APK için:"
echo "  cd app && flutter build apk --dart-define=SERVER_URL=$URL"
echo "Adres ilk 10-30 sn erişilemeyebilir. Kapatmak için Ctrl+C."
wait $TUNNEL_PID
