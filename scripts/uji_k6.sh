#!/usr/bin/env bash
# Menjalankan satu skenario uji beban k6 untuk N replika backend.
# Pakai: bash scripts/uji_k6.sh <jumlah_replika>      contoh: bash scripts/uji_k6.sh 1
# Hasil: results/summary_replikaN.json dan results/laporan_replikaN.html
set -uo pipefail
cd "$(dirname "$0")/.."

# Hindari error "failed to get console" Docker Compose di Git Bash Windows saat output dialihkan
export COMPOSE_PROGRESS=plain COMPOSE_ANSI=never BUILDKIT_PROGRESS=plain

N="${1:?Pakai: bash scripts/uji_k6.sh <jumlah_replika>}"
export PEAK_VUS="${PEAK_VUS:-100}"
export THINK_TIME="${THINK_TIME:-0.1}"
export RUN_LABEL="replika${N}"

echo "== [1/3] Scale backend menjadi ${N} replika =="
docker compose up -d --build --scale backend="${N}" || exit 1

echo "== [2/3] Menunggu Nginx mengenali ${N} replika =="
terlihat=0
for percobaan in $(seq 1 30); do
  terlihat=$(( $(for j in $(seq 1 $((N * 4))); do
      curl -s -o /dev/null -D - http://localhost:8088/health | tr -d '\r' \
        | awk -F': ' 'tolower($1)=="x-handled-by"{print $2}'
    done | sort -u | grep -c .) ))
  [ "$terlihat" -ge "$N" ] && break
  sleep 2
done
echo "Replika yang menjawab lewat Nginx: ${terlihat} dari ${N}"
docker compose ps backend

echo "== [3/3] Menjalankan k6 (PEAK_VUS=${PEAK_VUS}, label ${RUN_LABEL}) =="
echo "Dashboard live: buka http://localhost:5665 di browser selama tes berjalan"
docker compose --profile test run --rm -T --service-ports k6 < /dev/null
kode=$?
if [ "$kode" -eq 99 ]; then
  echo "CATATAN: k6 selesai, tetapi ada threshold yang TIDAK terpenuhi (exit 99). Hasil tetap tersimpan."
elif [ "$kode" -ne 0 ]; then
  echo "k6 gagal dijalankan (exit ${kode})."; exit "$kode"
fi
echo "Selesai. File hasil: results/summary_${RUN_LABEL}.json dan results/laporan_${RUN_LABEL}.html"
