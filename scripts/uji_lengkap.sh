#!/usr/bin/env bash
# Menjalankan SEMUA uji keandalan proyek kantin-po secara berurutan dan menyimpan log.
#   1. Status stack            4. Scale-out 3 replika (tanpa restart Nginx)
#   2. CRUD, alur status,      5. Data Immunity (docker rm -f lalu data tetap ada)
#      validasi & kode HTTP    6. Uji beban k6: 1 vs 2 vs 3 replika + tabel
#   3. Distribusi Round Robin
#
# Pakai (dari folder proyek):  bash scripts/uji_lengkap.sh
# Hanya bagian tertentu:       BAGIAN="2 3" bash scripts/uji_lengkap.sh
# Log tersimpan di:            results/log_uji_lengkap.txt
set -u
cd "$(dirname "$0")/.."

# Hindari error "failed to get console" Docker Compose di Git Bash Windows saat output dialihkan
export COMPOSE_PROGRESS=plain COMPOSE_ANSI=never BUILDKIT_PROGRESS=plain

URL="${URL:-http://localhost:8088}"
BAGIAN="${BAGIAN:-1 2 3 4 5 6}"
if [ "$BAGIAN" = "1 2 3 4 5 6" ]; then LOG="results/log_uji_lengkap.txt"; else LOG="results/log_uji_bagian_$(echo "$BAGIAN" | tr -d ' ').txt"; fi
# File sementara di folder proyek (path relatif) agar curl Windows & Git Bash membaca file yang sama
TMPF="results/.respon_sementara.tmp"
mkdir -p results

LULUS=0
GAGAL=0

judul() { printf "\n==================================================================\n %s\n==================================================================\n" "$1"; }

cek() {  # cek <nama> <lulus? 0/1> <keterangan>
  if [ "$2" -eq 0 ]; then LULUS=$((LULUS + 1)); printf "[LULUS] %s %s\n" "$1" "$3"
  else GAGAL=$((GAGAL + 1)); printf "[GAGAL] %s %s\n" "$1" "$3"; fi
}

uji() {  # uji <nama> <kode_harapan> <argumen curl...>
  local nama="$1" harap="$2"; shift 2
  local kode body
  kode=$(curl -s -o "$TMPF" -w "%{http_code}" "$@")
  body=$(tr -d '\r\n' < "$TMPF" | cut -c1-170)
  [ "$kode" = "$harap" ]; local r=$?
  cek "$(printf '%-44s' "$nama")" "$r" "harap $harap, dapat $kode | $body"
}

post_order() {  # post_order <json>  -> cetak id pesanan baru
  curl -s -X POST "$URL/orders" -H "Content-Type: application/json" -d "$1" \
    | sed -n 's/.*"id":\([0-9][0-9]*\).*/\1/p'
}

jumlah_pesanan() { curl -s "$URL/orders" | grep -o '"id":' | wc -l | tr -d ' '; }

daftar_replika() {  # daftar_replika <jumlah_request> -> ID unik yang menjawab
  for _ in $(seq 1 "$1"); do
    curl -s -o /dev/null -D - "$URL/health" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-handled-by"{print $2}'
  done
}

tunggu_replika() {  # tunggu_replika <N> : tunggu sampai Nginx melihat N replika (maks 60 dtk)
  local n=0
  for _ in $(seq 1 30); do
    n=$(daftar_replika $(( $1 * 4 )) | sort -u | grep -c .)
    [ "$n" -eq "$1" ] && break
    sleep 2
  done
  echo "$n"
}

bagian1() {
  judul "1. STATUS STACK"
  date
  docker info --format 'Docker host: {{.NCPU}} CPU, RAM {{.MemTotal}} byte, OS {{.OperatingSystem}}'
  docker compose ps
  uji "GET /health lewat Nginx" 200 "$URL/health"
}

bagian2() {
  judul "2. CRUD, ALUR STATUS, VALIDASI & KODE HTTP"
  local J='-H Content-Type:application/json'
  uji "GET /menu (8 menu)" 200 "$URL/menu"
  curl -s "$URL/menu" | grep -o '"id":' | wc -l | xargs printf "        jumlah menu: %s\n"
  uji "GET /orders" 200 "$URL/orders"

  echo "--- CREATE (POST /orders) ---"
  uji "POST pesanan valid" 201 -X POST "$URL/orders" $J -d '{"customer_name":"Uji Otomatis","nim":"101012300333","pickup_time":"11:45","menu_id":3,"quantity":2,"notes":"dari script uji"}'
  local ID; ID=$(sed -n 's/.*"id":\([0-9][0-9]*\).*/\1/p' "$TMPF")
  echo "        ID pesanan 'Uji Otomatis' = ${ID:-tidak ditemukan}"
  uji "POST tanpa body JSON" 400 -X POST "$URL/orders" $J -d 'bukan json'
  uji "POST field wajib kosong" 400 -X POST "$URL/orders" $J -d '{"customer_name":"","nim":"","pickup_time":"","menu_id":1,"quantity":1}'
  uji "POST quantity desimal (2.5)" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"12:00","menu_id":1,"quantity":2.5}'
  uji "POST quantity boolean (true)" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"12:00","menu_id":1,"quantity":true}'
  uji "POST quantity 0" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"12:00","menu_id":1,"quantity":0}'
  uji "POST quantity 21 (maks 20)" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"12:00","menu_id":1,"quantity":21}'
  uji "POST NIM berisi huruf" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"abc","pickup_time":"12:00","menu_id":1,"quantity":1}'
  uji "POST jam ambil bukan HH:MM" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"jam dua","menu_id":1,"quantity":1}'
  uji "POST jam ambil 06:00 (di luar jam buka)" 400 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"06:00","menu_id":1,"quantity":1}'
  uji "POST menu tidak ada (999)" 404 -X POST "$URL/orders" $J -d '{"customer_name":"Uji","nim":"101012300333","pickup_time":"12:00","menu_id":999,"quantity":1}'

  echo "--- READ dengan filter ---"
  uji "GET /orders?status=Diterima" 200 "$URL/orders?status=Diterima"
  uji "GET /orders?status=Salah (filter invalid)" 400 "$URL/orders?status=Salah"

  if [ -n "$ID" ]; then
    echo "--- UPDATE alur status pesanan #$ID ---"
    uji "PUT lompat Diterima->Siap Diambil" 400 -X PUT "$URL/orders/$ID/status" $J -d '{"status":"Siap Diambil"}'
    uji "PUT status tidak dikenal (Selesai)" 400 -X PUT "$URL/orders/$ID/status" $J -d '{"status":"Selesai"}'
    uji "PUT Diterima->Dimasak" 200 -X PUT "$URL/orders/$ID/status" $J -d '{"status":"Dimasak"}'
    uji "PUT mundur Dimasak->Diterima" 400 -X PUT "$URL/orders/$ID/status" $J -d '{"status":"Diterima"}'
    uji "PATCH Dimasak->Siap Diambil" 200 -X PATCH "$URL/orders/$ID/status" $J -d '{"status":"Siap Diambil"}'
    uji "PUT setelah status akhir" 400 -X PUT "$URL/orders/$ID/status" $J -d '{"status":"Dimasak"}'
  fi
  uji "PUT pesanan tidak ada (9999)" 404 -X PUT "$URL/orders/9999/status" $J -d '{"status":"Dimasak"}'

  echo "--- DELETE ---"
  local HAPUS; HAPUS=$(post_order '{"customer_name":"Pesanan Untuk Dihapus","nim":"101012300444","pickup_time":"13:00","menu_id":6,"quantity":1}')
  echo "        pesanan sementara dibuat, ID = ${HAPUS:-?}"
  uji "DELETE pesanan #${HAPUS:-?}" 200 -X DELETE "$URL/orders/${HAPUS:-0}"
  uji "DELETE pesanan yang sama lagi" 404 -X DELETE "$URL/orders/${HAPUS:-0}"

  echo "--- Penanganan error HTTP ---"
  uji "GET rute tidak ada (/api/tidak-ada)" 404 "$URL/api/tidak-ada"
  uji "POST /menu (method tidak diizinkan)" 405 -X POST "$URL/menu"
}

bagian3() {
  judul "3. DISTRIBUSI ROUND ROBIN (2 REPLIKA)"
  docker compose up -d --scale backend=2 >/dev/null 2>&1
  echo "Replika terlihat lewat Nginx: $(tunggu_replika 2)"
  bash scripts/cek_distribusi.sh 12
  local n; n=$(daftar_replika 8 | sort -u | grep -c .)
  [ "$n" -ge 2 ]; cek "Round Robin ke >= 2 replika" $? "($n replika menjawab)"
}

bagian4() {
  judul "4. SCALE-OUT 2 -> 3 REPLIKA TANPA RESTART NGINX"
  local awal akhir n
  awal=$(docker inspect -f '{{.State.StartedAt}}' kantin-po-nginx-1)
  echo "Nginx mulai berjalan sejak: $awal"
  docker compose up -d --scale backend=3
  n=$(tunggu_replika 3)
  docker compose ps
  bash scripts/cek_distribusi.sh 12
  akhir=$(docker inspect -f '{{.State.StartedAt}}' kantin-po-nginx-1)
  echo "Nginx mulai berjalan sejak: $akhir"
  [ "$n" -eq 3 ]; cek "Nginx mengenali 3 replika" $? "($n replika menjawab)"
  [ "$awal" = "$akhir" ]; cek "Nginx tidak di-restart saat scale-out" $? ""
}

bagian5() {
  judul "5. DATA IMMUNITY (docker rm -f SEMUA backend)"
  local sebelum sesudah kode ids
  sebelum=$(jumlah_pesanan)
  echo "Jumlah pesanan SEBELUM: $sebelum"
  curl -s "$URL/orders" | grep -o '"customer_name":"[^"]*","id":[0-9]*,"menu_category":"[^"]*","menu_id":[0-9]*,"menu_name":"[^"]*","nim":"[^"]*","notes":"[^"]*","pickup_time":"[^"]*","quantity":[0-9]*,"status":"[^"]*"' \
    | sed 's/"menu_category":"[^"]*",//; s/"notes":"[^"]*",//'
  ids=$(docker ps -aq --filter "label=com.docker.compose.project=kantin-po" --filter "label=com.docker.compose.service=backend")
  echo "Menghapus paksa kontainer backend:"; docker rm -f $ids
  docker compose ps
  kode=$(curl -s -o /dev/null -w "%{http_code}" "$URL/orders")
  echo "Request saat backend tidak ada -> HTTP $kode (502/503/504 = memang tidak ada backend yang bisa melayani)"
  docker compose up -d --scale backend=2
  tunggu_replika 2 >/dev/null
  docker compose ps
  sesudah=$(jumlah_pesanan)
  echo "Jumlah pesanan SESUDAH: $sesudah"
  docker volume inspect canteen-orders-data --format 'Volume {{.Name}} | driver {{.Driver}} | dibuat {{.CreatedAt}}'
  [ "$sebelum" = "$sesudah" ] && [ "$sebelum" -gt 0 ]; cek "Data tetap utuh setelah docker rm -f" $? "($sebelum -> $sesudah pesanan)"
}

bagian6() {
  judul "6. UJI BEBAN k6: 1 vs 2 vs 3 REPLIKA"
  for n in 1 2 3; do
    echo ">>> Skenario $n replika (mulai $(date +%H:%M:%S))"
    bash scripts/uji_k6.sh "$n"
    [ -f "results/summary_replika$n.json" ]; cek "File hasil k6 $n replika" $? ""
  done
  docker compose up -d --scale backend=2 >/dev/null 2>&1
  echo; echo "Tabel perbandingan:"
  (python scripts/ringkas_k6.py 2>/dev/null || python3 scripts/ringkas_k6.py)
}

main() {
  echo "Uji lengkap kantin-po | bagian: $BAGIAN | $(date)"
  for b in $BAGIAN; do "bagian$b"; done
  judul "RINGKASAN"
  echo "Pemeriksaan LULUS: $LULUS"
  echo "Pemeriksaan GAGAL: $GAGAL"
  echo "Log lengkap: $LOG"
}

main 2>&1 | tee "$LOG"
rm -f "$TMPF"
