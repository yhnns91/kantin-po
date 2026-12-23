#!/usr/bin/env bash
# Mengirim beberapa request ke Nginx lalu menampilkan replika mana yang menjawab.
# Pakai: bash scripts/cek_distribusi.sh [jumlah_request]   (default 12)
URL="${URL:-http://localhost:8088/health}"
JUMLAH="${1:-12}"

echo "Mengirim ${JUMLAH} request ke ${URL}"
for i in $(seq 1 "$JUMLAH"); do
  id=$(curl -s -o /dev/null -D - "$URL" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-handled-by"{print $2}')
  echo "Request ${i} -> dilayani kontainer ${id:-<tidak ada jawaban>}"
  echo "$id" >> /tmp/.distribusi_$$
done
echo "-----------------------------------------"
echo "Ringkasan (jumlah request per kontainer):"
sort /tmp/.distribusi_$$ | uniq -c
rm -f /tmp/.distribusi_$$
