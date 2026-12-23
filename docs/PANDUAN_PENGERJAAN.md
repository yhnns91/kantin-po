# Panduan Pengerjaan UAS Cloud Computing — kantin-po

Panduan langkah demi langkah untuk pemula. Semua perintah dijalankan di **Git Bash** (terminal VS Code → pilih "Git Bash").
Kerjakan **berurutan**. Setiap tahap punya bagian **"Hasil yang benar"** supaya kamu tahu langkahnya sudah berhasil.

> Aturan keamanan selama mengerjakan:
> - Jangan pernah menempel token (GitHub PAT `ghp_...`, authtoken ngrok, password Jenkins) ke chat, screenshot, video, atau file di repo (repo-nya Public).
> - Jangan menjalankan `docker compose down -v` atau `docker system prune` — perintah itu menghapus volume/data (termasuk data Jenkins).
> - Sebelum mengambil screenshot/merekam, jalankan `export PS1='\w $ '` agar nama komputer tidak tampil.

---

## Tahap 0 — Memahami isi proyek (baca sekali)

| Bagian | Fungsi dengan bahasa sederhana |
|---|---|
| `backend/app.py` | "Dapur" aplikasi. Menerima request (lihat menu, buat pesanan, ubah status, hapus) lalu menyimpan ke database SQLite. |
| `frontend/` | Tampilan web yang dibuka di browser. Memakai `fetch()` untuk memanggil API backend. |
| `nginx/nginx.conf` | "Resepsionis". Semua pengunjung masuk lewat Nginx, lalu Nginx membagi request ke beberapa backend secara bergiliran (Round Robin). |
| `docker-compose.yml` | "Denah gedung". Menjelaskan service apa saja yang dijalankan (nginx, backend, k6), jaringan `app-net`, dan volume data. |
| `canteen-orders-data` | "Gudang" data. Volume Docker tempat database disimpan; tidak ikut terhapus walau kontainer dihapus. |
| `tests/stress_test.js` | Skenario uji beban k6: banyak "pengguna virtual" menembak aplikasi bersamaan. |
| `Jenkinsfile` | **Bagianmu.** Resep otomatisasi: setiap ada `git push`, Jenkins mengambil kode → cek sintaks → build & deploy 2 replika → cek kesehatan. |
| `README.md` | **Bagianmu.** Dokumentasi yang dibaca dosen. |

Istilah penting:
- **Kontainer**: aplikasi yang dibungkus beserta semua kebutuhannya, jalan terisolasi.
- **Replika**: salinan kontainer backend yang sama. `--scale backend=3` artinya 3 salinan.
- **X-Handled-By**: label di setiap respons yang menyebut kontainer mana yang melayani. Dipakai untuk membuktikan Round Robin.
- **Webhook**: GitHub "menelepon" Jenkins setiap ada push, sehingga build jalan otomatis.

---

## Tahap 1 — Persiapan laptop

1. Buka **Docker Desktop**, tunggu sampai tulisan di kiri bawah **Engine running** (hijau).
2. Buka VS Code → menu **Terminal → New Terminal** → di pojok kanan panel terminal klik panah `˅` → pilih **Git Bash**.
3. Sembunyikan nama komputer:
   ```bash
   export PS1='\w $ '
   ```
4. Cek semua alat:
   ```bash
   docker --version
   docker compose version
   git --version
   curl --version | head -1
   python --version
   ```
   **Hasil yang benar:** kelimanya menampilkan nomor versi, tidak ada `command not found`.
5. Cek kontainer Jenkins dari UTS:
   ```bash
   docker ps -a --filter "name=jenkins" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
   ```
   **Hasil yang benar:** ada baris `jenkins-server` (atau nama lain berisi "jenkins"). Status boleh `Exited`, nanti dinyalakan di Tahap 7.

---

## Tahap 2 — Menyiapkan repositori GitHub kelompok

### 2A. Jika repo kelompok SUDAH ada (misalnya dibuat Dimas)
1. Minta pemilik repo menambahkan akunmu: GitHub repo → **Settings → Collaborators → Add people** → `yhnns91`.
2. Buka email/notifikasi GitHub → **Accept invitation**.
3. Clone repo:
   ```bash
   cd ~/Documents
   git clone https://github.com/<pemilik>/<nama-repo>.git
   cd <nama-repo>
   ls
   ```

### 2B. Jika repo BELUM ada
1. Buka https://github.com/new → Repository name `kantin-po` → **Public** → jangan centang "Add a README" → **Create repository**.
2. Tambahkan semua anggota sebagai collaborator (Settings → Collaborators).
3. Clone:
   ```bash
   cd ~/Documents
   git clone https://github.com/yhnns91/kantin-po.git
   cd kantin-po
   ```

### 2C. Pastikan identitas Git benar (agar commit tercatat atas namamu)
```bash
git config --global user.name
git config --global user.email
```
Email harus **sama dengan email akun GitHub-mu** (lihat GitHub → Settings → Emails). Jika berbeda:
```bash
git config --global user.name "Yohannes Novensius Sirait"
git config --global user.email "email-github-kamu@contoh.com"
```

---

## Tahap 3 — Memasukkan file perbaikan ke repo

1. Di File Explorer, klik kanan `kantin-po-perbaikan.zip` → **Extract All...** → Extract (hasilnya folder `kantin-po-perbaikan` di Downloads).
2. Salin isinya ke folder repo (jalankan dari dalam folder repo):
   ```bash
   cp -r ~/Downloads/kantin-po-perbaikan/kantin-po/. .
   ```
3. Jika di repo masih ada file lama `nginx.conf` di folder paling luar, hapus (sudah pindah ke `nginx/nginx.conf`):
   ```bash
   git rm -f --ignore-unmatch nginx.conf
   rm -f nginx.conf
   ```
4. Lihat perubahan:
   ```bash
   git status
   ```
   **Hasil yang benar:** muncul daftar file baru/berubah: `backend/app.py`, `nginx/`, `docker-compose.yml`, `Jenkinsfile`, `README.md`, dll.

> **Belum di-commit dulu.** Kita uji di laptop (Tahap 4–6) sampai semua jalan, baru commit (Tahap 8).
> Jika repo kelompok sudah berisi kode, jangan push file temanmu atas namamu tanpa memberi tahu mereka — lihat pembagian commit di Tahap 8.

---

## Tahap 4 — Menjalankan aplikasi di laptop

1. Matikan stack lama (jika pernah dijalankan) **tanpa** menghapus data:
   ```bash
   docker compose down
   ```
2. Build dan jalankan 2 replika backend:
   ```bash
   docker compose up -d --build --scale backend=2
   ```
   Proses pertama 1–3 menit (mengunduh image Python & Nginx).
3. Cek status:
   ```bash
   docker compose ps
   ```
   **Hasil yang benar:** 3 baris: `kantin-po-backend-1`, `kantin-po-backend-2` (status `Up ... (healthy)`), `kantin-po-nginx-1` (`Up`, port `0.0.0.0:8088->80/tcp`).
4. Buka browser → **http://localhost:8088**. Pojok kanan atas tampil `Node: <ID kontainer>`.

**Jika gagal:**
- `port is already allocated` → ada program lain memakai port 8088. Cek `docker ps --format "{{.Names}} {{.Ports}}"`.
- `nginx` terus `Restarting` → lihat log: `docker compose logs nginx --tail=30`, kirim hasilnya.

---

## Tahap 5 — Menguji fitur (CRUD, alur status, validasi)

### 5.1 Lewat tampilan web
1. Isi form: Nama, NIM (angka), Jam Ambil 12:00, pilih menu, jumlah 2 → **Kirim Pesanan**. Muncul di "Papan Antrean Dapur" berstatus **Diterima**.
2. Klik **Mulai Masak** → status **Dimasak**. Klik **Tandai Siap** → **Siap Diambil** (tampil "Selesai · menunggu diambil").
3. Klik **Hapus** → pesanan hilang.
4. Coba Jam Ambil `06:00` → muncul pesan merah "Jam ambil harus di antara 07:30 dan 16:00".

### 5.2 Lewat curl (bukti validasi & kode status)
```bash
# 201 - pesanan valid
curl -s -w "\nHTTP %{http_code}\n" -X POST http://localhost:8088/orders -H "Content-Type: application/json" \
  -d '{"customer_name":"Raka","nim":"101012300111","pickup_time":"12:00","menu_id":1,"quantity":2}'

# 400 - quantity desimal
curl -s -w "\nHTTP %{http_code}\n" -X POST http://localhost:8088/orders -H "Content-Type: application/json" \
  -d '{"customer_name":"Raka","nim":"101012300111","pickup_time":"12:00","menu_id":1,"quantity":2.5}'

# 404 - menu tidak ada
curl -s -w "\nHTTP %{http_code}\n" -X POST http://localhost:8088/orders -H "Content-Type: application/json" \
  -d '{"customer_name":"Raka","nim":"101012300111","pickup_time":"12:00","menu_id":999,"quantity":1}'

# Lihat ID pesanan terakhir
curl -s http://localhost:8088/orders | head -c 400; echo

# 400 - lompat status (ganti 1 dengan ID pesanan yang masih "Diterima")
curl -s -w "\nHTTP %{http_code}\n" -X PUT http://localhost:8088/orders/1/status -H "Content-Type: application/json" -d '{"status":"Siap Diambil"}'

# 200 - maju satu langkah
curl -s -w "\nHTTP %{http_code}\n" -X PUT http://localhost:8088/orders/1/status -H "Content-Type: application/json" -d '{"status":"Dimasak"}'

# 404 - hapus pesanan yang tidak ada
curl -s -w "\nHTTP %{http_code}\n" -X DELETE http://localhost:8088/orders/9999
```
**Hasil yang benar:** kode HTTP berurutan `201, 400, 404, (daftar), 400, 200, 404`.

---

## Tahap 6 — Load balancing, data immunity, dan uji k6

### 6.1 Distribusi Round Robin
```bash
bash scripts/cek_distribusi.sh 12
```
**Hasil yang benar:** request bergantian di 2 ID kontainer, masing-masing 6.

Scale-out ke 3 replika **tanpa restart Nginx**:
```bash
docker compose up -d --scale backend=3
sleep 8
bash scripts/cek_distribusi.sh 12
```
**Hasil yang benar:** 3 ID kontainer berbeda, masing-masing ±4.

### 6.2 Data Immunity
```bash
# Catat jumlah pesanan sekarang
curl -s http://localhost:8088/orders | grep -o '"id":' | wc -l

# Hapus paksa SEMUA kontainer backend
docker rm -f $(docker ps -aq --filter "label=com.docker.compose.project=kantin-po" --filter "label=com.docker.compose.service=backend")
docker compose ps

# Bangun ulang
docker compose up -d --scale backend=2
sleep 8

# Jumlah pesanan harus sama seperti sebelum dihapus
curl -s http://localhost:8088/orders | grep -o '"id":' | wc -l
docker volume inspect canteen-orders-data
```

### 6.3 Uji beban k6 (1 vs 2 vs 3 replika)
Tutup aplikasi berat lain (browser dengan banyak tab, game), colokkan charger. Jalankan satu per satu, tunggu tiap tes selesai (±1,5 menit):
```bash
bash scripts/uji_k6.sh 1
bash scripts/uji_k6.sh 2
bash scripts/uji_k6.sh 3
python scripts/ringkas_k6.py
```
Selama tes jalan, buka **http://localhost:5665** untuk melihat grafik live.
**Hasil yang benar:** di folder `results/` ada `summary_replika1.json`, `summary_replika2.json`, `summary_replika3.json`,
file `laporan_replikaN.html`, dan `tabel_k6.md`. Salin isi `tabel_k6.md` ke README bagian 7.1.

Jika ada tes yang **tidak lulus threshold** (misalnya 1 replika p95 > 300 ms), **itu normal dan justru menunjukkan
perlunya scale-out**. Jangan dihapus atau diubah angkanya; jelaskan di bagian Analisis.

---

## Tahap 7 — Jenkins CI/CD + GitHub Webhook (bagian utamamu)

### 7.1 Nyalakan Jenkins & cek alatnya
```bash
docker start jenkins-server
docker exec jenkins-server docker version --format "{{.Server.Version}}"
docker exec jenkins-server docker compose version
```
**Hasil yang benar:** perintah ke-2 menampilkan versi Docker, perintah ke-3 menampilkan `Docker Compose version v2...`.
Jika perintah ke-3 error `'compose' is not a docker command`, pasang plugin compose di kontainer Jenkins:
```bash
docker exec -u root jenkins-server sh -c 'mkdir -p /usr/local/lib/docker/cli-plugins && curl -fsSL https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64 -o /usr/local/lib/docker/cli-plugins/docker-compose && chmod +x /usr/local/lib/docker/cli-plugins/docker-compose'
docker exec jenkins-server docker compose version
```

Buka **http://localhost:8080** → login Jenkins.

### 7.2 Buat GitHub Personal Access Token (PAT)
1. GitHub → foto profil → **Settings → Developer settings → Personal access tokens → Tokens (classic) → Generate new token (classic)**.
2. Note: `jenkins-kantin-po`, Expiration: 30 days, centang scope **repo** dan **admin:repo_hook** → **Generate token**.
3. Salin token (hanya tampil sekali). **Jangan** tempel di chat/README.

### 7.3 Simpan PAT di Jenkins
**Manage Jenkins → Credentials → System → Global credentials → Add Credentials**:
- Kind: **Username with password**
- Username: `yhnns91` (username GitHub)
- Password: tempel PAT
- ID: `github-pat`
→ **Create**.

### 7.4 Buat job Pipeline
1. Dashboard → **New Item** → nama `kantin-po-pipeline` → pilih **Pipeline** → OK.
2. Bagian **Triggers / Build Triggers**: centang **GitHub hook trigger for GITScm polling**.
3. Bagian **Pipeline**:
   - Definition: **Pipeline script from SCM**
   - SCM: **Git**
   - Repository URL: `https://github.com/<pemilik>/<nama-repo>.git`
   - Credentials: pilih `yhnns91/****** (github-pat)`
   - Branch Specifier: `*/main`
   - Script Path: `Jenkinsfile`
4. **Save**.

> Jenkinsfile dibaca dari GitHub, jadi job ini baru bisa jalan setelah file perbaikan di-push (Tahap 8).

### 7.5 Pasang ngrok & webhook
1. Terminal baru (biarkan tetap terbuka):
   ```bash
   ngrok http 8080
   ```
   Salin URL `https://xxxx.ngrok-free.app` di baris **Forwarding**.
2. GitHub repo → **Settings → Webhooks → Add webhook**:
   - Payload URL: `https://xxxx.ngrok-free.app/github-webhook/` (wajib diakhiri `/github-webhook/`)
   - Content type: `application/json`
   - Event: **Just the push event**, centang **Active** → **Add webhook**.
3. Refresh halaman webhook → tab **Recent Deliveries** → ada centang hijau (respons `200`).

Catatan: URL ngrok gratis berubah setiap ngrok dimatikan. Jika berubah, edit Payload URL webhook.

---

## Tahap 8 — Commit & push (setiap anggota punya commit)

Saran pembagian commit (lihat juga `docs/PERUBAHAN.md`):

| Anggota | File |
|---|---|
| Backend (Dimas) | `backend/app.py`, `backend/Dockerfile`, `backend/.dockerignore` |
| Frontend | `frontend/app.js` |
| Docker/Nginx/k6 | `nginx/`, `docker-compose.yml`, `.dockerignore`, `tests/stress_test.js`, `scripts/uji_k6.sh`, `scripts/cek_distribusi.sh`, hapus `nginx.conf` lama |
| Yohannes (Jenkins & Dokumentasi) | `Jenkinsfile`, `README.md`, `.gitattributes`, `.gitignore`, `scripts/ringkas_k6.py`, `docs/`, `results/` |

**Urutan push penting:** backend → frontend → Docker/Nginx/k6 → terakhir Jenkinsfile & README. Jika Jenkinsfile baru
di-push saat `docker-compose.yml` lama (port 8080 + bind mount) masih ada di repo, pipeline akan gagal.

Cara commit bagianmu:
```bash
git add Jenkinsfile README.md .gitattributes .gitignore scripts/ringkas_k6.py docs/ results/
git commit -m "ci: Jenkinsfile 4 stage + webhook trigger; docs: README lengkap & hasil k6"
git push origin main
```
Jika teman tidak sempat commit sendiri, kamu boleh commit bagian mereka **setelah memberi tahu**, tetapi pastikan
setiap anggota tetap punya minimal satu commit atas nama akunnya sendiri (misalnya mengisi nama & NIM di README lewat
tombol ✏️ Edit di GitHub — commit lewat web otomatis berlabel **Verified**).

Setelah push: buka Jenkins → job `kantin-po-pipeline` harus **mulai sendiri** dalam beberapa detik.
**Hasil yang benar:** keempat stage hijau di **Stage View**, Console Output diakhiri `Finished: SUCCESS`.

Uji webhook sekali lagi (untuk video): ubah sedikit README → commit → push → build berikutnya otomatis jalan.

---

## Tahap 9 — Finalisasi README & video

1. Ganti semua bagian bertanda `TODO` di README: link repo, nama & NIM anggota 2 dan 3, tabel k6 dari `results/tabel_k6.md`, spesifikasi laptop, analisis, link video.
2. Rekam video mengikuti `docs/NASKAH_VIDEO.md` (6–8 menit).
3. Setelah dinilai: hapus PAT di GitHub (Settings → Developer settings → Tokens → Delete) dan reset authtoken ngrok.
