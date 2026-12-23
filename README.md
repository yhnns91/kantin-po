# Pre-Order Menu Kantin Kampus

Proyek Tugas Besar Akhir Semester (UAS) Mata Kuliah **Cloud Computing** — **Topik 6: Pre-Order Menu Kantin**.

Aplikasi web berbasis kontainer untuk memesan menu kantin sebelum jam istirahat, dengan alur status
**Diterima → Dimasak → Siap Diambil**. Proyek ini memakai **Nginx Round Robin Load Balancer**, **horizontal scaling**
(`--scale backend=N`), **Docker Named Volume** untuk persistensi data, **uji beban Grafana k6**, dan
**pipeline Jenkins CI/CD** yang dipicu otomatis oleh **GitHub Webhook**.

- Repository GitHub: https://github.com/yhnns91/kantin-po
- Video demo (6–8 menit): diunggah melalui LMS LMS `<link video>` <!-- TODO: isi setelah video diunggah -->

---

## 1. Anggota Kelompok & Pembagian Peran

| No | Nama | NIM | Peran |
| :- | :--- | :--- | :--- |
| 1 | Dimas Reza Maulana | 101012300108 | Backend API (Flask) & Docker |
| 2 | Nama Anggota 2 <!-- TODO --> | NIM Anggota 2 <!-- TODO --> | Frontend UI (HTML/CSS/Vanilla JS) |
| 3 | Nama Anggota 3 <!-- TODO --> | NIM Anggota 3 <!-- TODO --> | Docker Compose, Nginx Load Balancer & Stress Test k6 |
| 4 | Yohannes Novensius Sirait | 101012300348 | Jenkins CI/CD & Dokumentasi |

Setiap anggota melakukan commit ke branch `main` sesuai bagian masing-masing (lihat `git log`).

---

## 2. Arsitektur Sistem

### 2.1 Diagram Jaringan & Volume

```mermaid
flowchart LR
    U["Browser / curl<br/>(host: localhost:8088)"] -->|"port 8088 → 80"| N
    K6["grafana/k6<br/>(service k6, profile test)"] -->|"http://nginx"| N
    J["Jenkins<br/>(git push → webhook)"] -.->|"docker compose up --scale backend=2"| N

    subgraph NET["Custom Bridge Network: app-net (kantin-po_app-net)"]
        N["Nginx 1.29<br/>Reverse Proxy L7<br/>Round Robin + frontend statis"]
        B1["backend replika 1<br/>Flask + Gunicorn :5000"]
        B2["backend replika 2<br/>Flask + Gunicorn :5000"]
        B3["backend replika N<br/>Flask + Gunicorn :5000"]
        N -->|"upstream backend_pool"| B1
        N --> B2
        N --> B3
    end

    V[("Named Volume<br/>canteen-orders-data<br/>/data/canteen.db (SQLite WAL)")]
    B1 --- V
    B2 --- V
    B3 --- V
```

Versi teks (jika Mermaid tidak tampil):

```text
  Browser / k6  ──►  Nginx (:8088 → :80)  ── Round Robin ──►  backend-1 :5000 ─┐
                     - frontend statis                         backend-2 :5000 ─┼──► Volume canteen-orders-data
                     - header X-Handled-By                     backend-N :5000 ─┘     (/data/canteen.db)
                 └──────────────── Custom Bridge Network: app-net ────────────────┘
```

### 2.2 Penjelasan Komponen

| Komponen | Isi | Keterangan |
| :--- | :--- | :--- |
| `nginx` | Image `kantin-po-nginx` (dari `nginx:1.29-alpine`) | Satu-satunya pintu masuk publik (`8088:80`). Menyajikan frontend dan meneruskan `/menu`, `/orders`, `/health`, `/api/*` ke `backend_pool` secara **Round Robin**. |
| `backend` | Image `kantin-po-backend` (Python 3.12 + Flask + Gunicorn) | REST API. **Tidak membuka port ke host**, sehingga bisa di-*scale* tanpa bentrok port. Setiap respons membawa header `X-Handled-By` = ID kontainer. |
| `k6` | Image `grafana/k6` (profile `test`) | Hanya berjalan saat uji beban. Terhubung ke `app-net`, menembak `http://nginx`. |
| `app-net` | Custom bridge network | Semua service saling memanggil dengan **nama service** (DNS Docker), tanpa IP hardcode. |
| `canteen-orders-data` | Docker Named Volume | Menyimpan database SQLite. Data tetap ada walau kontainer backend dihapus paksa (`docker rm -f`). |

### 2.3 Keputusan Teknis Penting

1. **Nginx mengenali replika baru secara otomatis.** `nginx.conf` memakai `resolver 127.0.0.11 valid=5s` dan
   `server backend:5000 resolve;` di dalam `upstream` (fitur Nginx ≥ 1.27.3). Saat backend di-*scale* dari 1 → 3
   atau kontainer dibuat ulang setelah `docker rm -f`, Nginx memperbarui daftar IP replika dalam ±5 detik tanpa restart.
2. **Port publik 8088**, bukan 8080, karena port 8080 dipakai Jenkins.
3. **Konfigurasi Nginx & frontend di-*bake* ke dalam image** (bukan bind mount), agar deploy dari kontainer Jenkins
   (Docker-out-of-Docker) tidak gagal karena path folder tidak ditemukan di host.
4. **1 worker Gunicorn per replika** (diatur lewat `GUNICORN_WORKERS`), agar kapasitas bertambah nyata ketika jumlah replika ditambah.

---

## 3. Fitur Backend & Aturan Bisnis

- **Relasi 2 entitas:** `menu` (katalog) ↔ `orders` (pesanan), `orders.menu_id → menu.id` (foreign key).
- **Workflow status** hanya boleh maju satu langkah: `Diterima → Dimasak → Siap Diambil`.
  Melompat (`Diterima → Siap Diambil`), mundur, atau mengubah pesanan yang sudah `Siap Diambil` ditolak dengan **400**.
- **Validasi input `POST /orders`:**
  - `customer_name` wajib, 2–100 karakter
  - `nim` wajib, 8–15 digit angka
  - `pickup_time` format `HH:MM` dan di antara jam operasional `07:30–16:00`
  - `menu_id` & `quantity` harus bilangan bulat (desimal/boolean ditolak), `quantity` 1–20
  - menu harus ada (**404** bila tidak) dan berstatus `Tersedia`
  - `notes` maksimal 200 karakter
- Semua error dikembalikan dalam format **JSON** (termasuk 404 rute tidak ada dan 405 method salah).
- `/health` juga memeriksa koneksi database.

---

## 4. Daftar Endpoint API

Semua respons menyertakan header `X-Handled-By` dan field `container_id`. Setiap endpoint juga tersedia dengan prefix `/api` (misal `/api/orders`).

| Method | Endpoint | Deskripsi | Status Code |
| :--- | :--- | :--- | :--- |
| `GET` | `/health` | Cek kesehatan layanan, database & ID kontainer | `200`, `503` |
| `GET` | `/menu` | Daftar menu kantin | `200` |
| `GET` | `/orders` | Daftar pesanan (opsional `?status=Diterima` / `Dimasak` / `Siap Diambil`) | `200`, `400` |
| `POST` | `/orders` | Membuat pre-order baru (status awal `Diterima`) | `201`, `400`, `404` |
| `PUT` / `PATCH` | `/orders/{id}/status` | Memajukan status pesanan | `200`, `400`, `404` |
| `DELETE` | `/orders/{id}` | Menghapus pesanan | `200`, `404` |

Contoh body `POST /orders`:

```json
{
  "customer_name": "Raka Pratama",
  "nim": "101012300111",
  "pickup_time": "12:00",
  "menu_id": 1,
  "quantity": 2,
  "notes": "Tidak pedas"
}
```

Contoh body `PUT /orders/1/status`:

```json
{ "status": "Dimasak" }
```

Contoh respons error transisi tidak valid (400):

```json
{
  "error": "Transisi 'Diterima' -> 'Siap Diambil' tidak diizinkan. Status berikutnya yang valid: 'Dimasak'.",
  "container_id": "3f2a9c1b7d4e"
}
```

---

## 5. Struktur Folder

```text
kantin-po/
├── backend/
│   ├── app.py              # REST API Flask
│   ├── Dockerfile
│   └── requirements.txt
├── frontend/               # index.html, style.css, app.js (Vanilla JS + fetch)
├── nginx/
│   ├── Dockerfile          # image Nginx berisi nginx.conf + frontend
│   └── nginx.conf          # upstream Round Robin + resolver DNS Docker
├── tests/stress_test.js    # skenario k6 (ramp-up)
├── scripts/
│   ├── cek_distribusi.sh   # cek pembagian request (X-Handled-By)
│   ├── uji_k6.sh           # scale N replika + jalankan k6
│   └── ringkas_k6.py       # buat tabel perbandingan hasil k6
├── results/                # hasil k6 (JSON, HTML, tabel)
├── docker-compose.yml
└── Jenkinsfile
```

---

## 6. Panduan Instalasi & Menjalankan Secara Lokal

**Prasyarat:** Docker Desktop (Docker Engine + Docker Compose v2), Git, Git Bash (Windows) atau terminal Linux/macOS.

```bash
git clone https://github.com/yhnns91/kantin-po.git
cd kantin-po

# Build image & jalankan dengan 2 replika backend
docker compose up -d --build --scale backend=2

# Cek status kontainer
docker compose ps
```

Buka aplikasi di **http://localhost:8088**.

Untuk menghentikan aplikasi tanpa menghapus data: `docker compose down` (jangan tambahkan `-v`, karena `-v` menghapus volume data).

### 6.1 Uji Load Balancing (header `X-Handled-By`)

```bash
bash scripts/cek_distribusi.sh 12
```

Atau manual:

```bash
for i in $(seq 1 6); do curl -s -o /dev/null -D - http://localhost:8088/health | grep -i x-handled-by; done
```

Nilai `X-Handled-By` akan bergantian di antara ID kontainer backend (Round Robin).

### 6.2 Uji Data Immunity (Persistensi Named Volume)

```bash
# 1) Buat satu pesanan (atau lewat UI)
curl -s -X POST http://localhost:8088/orders -H "Content-Type: application/json" \
  -d '{"customer_name":"Uji Volume","nim":"101012300999","pickup_time":"12:00","menu_id":1,"quantity":1}'

# 2) Hapus paksa SEMUA kontainer backend
docker rm -f $(docker ps -aq --filter "label=com.docker.compose.project=kantin-po" --filter "label=com.docker.compose.service=backend")

# 3) Hidupkan lagi backend
docker compose up -d --scale backend=2

# 4) Pesanan "Uji Volume" masih ada
curl -s http://localhost:8088/orders
docker volume inspect canteen-orders-data
```

---

## 7. Uji Beban Grafana k6 (1 vs 2 vs 3 Replika)

Skenario `tests/stress_test.js`: ramp-up `15s → 30% VU`, `30s → 100 VU`, tahan `30s`, turun `15s`.
Setiap iterasi memanggil `/health`, `/menu`, `/orders`. Threshold: `p(95) < 300 ms` dan error `< 1%`.

```bash
bash scripts/uji_k6.sh 1     # 1 replika
bash scripts/uji_k6.sh 2     # 2 replika
bash scripts/uji_k6.sh 3     # 3 replika
python scripts/ringkas_k6.py # buat tabel perbandingan
```

Selama tes berjalan, dashboard live k6 dapat dibuka di **http://localhost:5665**. Hasil disimpan di
`results/summary_replikaN.json` dan `results/laporan_replikaN.html`.

### 7.1 Hasil Pengujian

Pengujian dijalankan pada 23 Desember 2026 dengan `bash scripts/uji_lengkap.sh` (log lengkap: `results/log_uji_lengkap.txt`).
Skenario sama untuk ketiga kondisi: 100 VU puncak, think time 0,1 detik, durasi 1 menit 30 detik.

| Replika backend | VU puncak | Total request | RPS (req/s) | Avg (ms) | Median (ms) | p(90) (ms) | p(95) (ms) | Error (%) | p95 < 300 ms | Error < 1% | Kenaikan RPS vs 1 replika |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 100 | 59.061 | 655,93 | 66,80 | 77,53 | 110,50 | 115,53 | 0,00 | LULUS | LULUS | 1,00x |
| 2 | 100 | 87.201 | 968,12 | 34,37 | 3,95 | 101,05 | 108,43 | 0,00 | LULUS | LULUS | 1,48x |
| 3 | 100 | 127.410 | 1.415,28 | 12,93 | 1,95 | 53,80 | 59,56 | 0,00 | LULUS | LULUS | 2,16x |

Spesifikasi perangkat uji: laptop Intel Core i5-12450H, RAM 16 GB, Windows 11; Docker Desktop dengan alokasi 12 CPU dan
7,57 GiB RAM. Nginx, k6, dan semua replika backend berjalan di laptop yang sama.

Laporan grafik k6 per skenario: `results/laporan_replika1.html`, `results/laporan_replika2.html`, `results/laporan_replika3.html`.

### 7.2 Analisis

1. **Throughput naik seiring jumlah replika.** RPS naik dari 655,93 (1 replika) menjadi 968,12 (2 replika, 1,48x) dan
   1.415,28 (3 replika, 2,16x). Total request yang dilayani dalam durasi yang sama naik dari 59.061 menjadi 127.410.
2. **Latensi turun.** Rata-rata latensi turun dari 66,80 ms → 34,37 ms → 12,93 ms, dan p(95) turun dari 115,53 ms →
   108,43 ms → 59,56 ms. Pada 1 replika, median 77,53 ms menunjukkan sebagian besar request harus mengantre di satu proses
   Gunicorn (1 worker per replika). Dengan 2–3 replika, median turun ke 1,95–3,95 ms karena beban dibagi Round Robin oleh Nginx.
3. **Semua skenario memenuhi threshold** (p95 < 300 ms dan error < 1%, error 0%), sehingga aplikasi tetap andal; scale-out
   memberi ruang kapasitas yang jauh lebih besar dan latensi yang lebih rendah pada beban yang sama.
4. **Kenaikan tidak linear.** Efisiensi per replika sekitar 74% (2 replika) dan 72% (3 replika). Penyebabnya, Nginx,
   k6, dan seluruh replika berbagi CPU laptop yang sama, setiap request melewati satu Nginx, dan semua replika memakai satu
   file database SQLite di named volume yang sama.

### 7.3 Ringkasan Uji Keandalan Lain

| Uji | Hasil |
|---|---|
| CRUD, alur status, validasi & kode HTTP | Semua pemeriksaan lulus (201/200/400/404/405 sesuai harapan) |
| Distribusi Round Robin 2 replika (12 request) | 6 : 6, bergantian di 2 kontainer |
| Scale-out 2 → 3 replika | 4 : 4 : 4 di 3 kontainer; Nginx tidak di-restart (waktu start Nginx sama sebelum & sesudah) |
| Data Immunity | 2 pesanan sebelum `docker rm -f` semua backend → saat backend tidak ada Nginx menjawab 504 → setelah backend dibangun ulang tetap 2 pesanan |

## 8. Pipeline Jenkins CI/CD

Pipeline didefinisikan di `Jenkinsfile` dan berjalan otomatis setiap ada `git push` ke branch `main`
(GitHub Webhook → Jenkins, trigger `githubPush()`).

| Stage | Perintah utama | Tujuan |
| :--- | :--- | :--- |
| 1. Checkout SCM | `checkout scm` | Mengambil kode terbaru dari GitHub (memakai credential GitHub PAT) |
| 2. Syntax & Integrity Test | `docker compose config -q`, `python -m py_compile backend/app.py` | Pipeline **berhenti** jika compose tidak valid atau ada error sintaks Python |
| 3. Build & Scale Deploy | `docker compose up -d --build --scale backend=2` | Build image dan deploy 2 replika backend |
| 4. Health Check Verification | `curl -f http://nginx/health` (dari kontainer curl di `app-net`) + cek ≥ 2 `X-Handled-By` berbeda | Memastikan aplikasi sehat dan load balancing bekerja |

Ringkasan konfigurasi:

1. Jenkins berjalan di kontainer dengan akses `/var/run/docker.sock` (Docker CLI + Compose plugin terpasang).
2. Credential **GitHub Personal Access Token** disimpan di *Jenkins → Credentials* (tidak pernah ditulis di repo).
3. Job tipe **Pipeline** → *Pipeline script from SCM* → Git → URL repo → branch `*/main` → Script Path `Jenkinsfile`,
   dengan centang **GitHub hook trigger for GITScm polling**.
4. GitHub → *Settings → Webhooks* → Payload URL `https://<url-publik-jenkins>/github-webhook/`, content type
   `application/json`, event *Just the push event*. URL publik dibuat dengan ngrok karena Jenkins berjalan di laptop.

---

## 9. Bukti & Demo Video

Video (6–8 menit) memperlihatkan: CRUD & workflow status di UI, distribusi `X-Handled-By`, k6 live saat scale-out,
uji Data Immunity (`docker rm -f` lalu data tetap ada), dan CI/CD (`git push` → Jenkins otomatis deploy).

Link video: `<link video>` <!-- TODO -->
