# Naskah Video Demo (target 7 menit)

Persiapan sebelum merekam:
- Docker Desktop & Jenkins menyala, ngrok berjalan, webhook berstatus hijau.
- `export PS1='\w $ '` di setiap terminal. Tutup tab/jendela yang menampilkan token, email, atau notifikasi pribadi.
- Siapkan 3 jendela: browser (aplikasi `localhost:8088`, Jenkins `localhost:8080`, GitHub repo), terminal Git Bash, VS Code.
- Jalankan dulu `docker compose up -d --build --scale backend=2`.

| Waktu | Bagian (wajib di panduan) | Yang ditampilkan | Contoh narasi |
|---|---|---|---|
| 0:00–0:40 | Pembuka | Halaman README di GitHub (anggota, topik, diagram) | "Kami kelompok ..., topik 6 Pre-Order Menu Kantin. Arsitekturnya: Nginx sebagai load balancer, backend Flask yang bisa di-scale, dan named volume untuk data, semua di jaringan app-net." |
| 0:40–1:00 | Arsitektur | `docker compose ps`, `docker network inspect kantin-po_app-net --format '{{range .Containers}}{{.Name}} {{end}}'` | "Ada nginx dan 2 replika backend. Backend tidak membuka port ke host; hanya Nginx di port 8088." |
| 1:00–2:30 | (1) CRUD & workflow UI | Buat pesanan → Mulai Masak → Tandai Siap → Hapus; coba jam ambil 06:00 (ditolak) | "Status hanya bisa maju Diterima, Dimasak, Siap Diambil. Input tidak valid ditolak dengan kode 400." |
| 2:30–3:15 | (2) Distribusi X-Handled-By | `bash scripts/cek_distribusi.sh 12`, tunjukkan juga label Node di pojok UI berubah saat refresh | "Header X-Handled-By menunjukkan request dibagi bergiliran ke dua kontainer." |
| 3:15–4:45 | (3) k6 live saat scale-out | Terminal: `bash scripts/uji_k6.sh 3` + browser `localhost:5665`; lalu tampilkan tabel 1 vs 2 vs 3 di README | "Saat backend di-scale menjadi 3, RPS naik dan p95 turun. Tabelnya: ..." (bacakan angka sendiri) |
| 4:45–5:45 | (4) Data Immunity | Hitung pesanan → `docker rm -f $(docker ps -aq --filter "label=com.docker.compose.project=kantin-po" --filter "label=com.docker.compose.service=backend")` → `docker compose ps` → `docker compose up -d --scale backend=2` → hitung lagi / refresh UI | "Semua kontainer backend dihapus paksa, tetapi setelah dibangun ulang data pesanan tetap ada karena tersimpan di named volume canteen-orders-data." |
| 5:45–7:15 | (5) CI/CD git push → Jenkins | Ubah 1 baris README di VS Code → `git commit` → `git push` → pindah ke Jenkins, build baru muncul sendiri → Stage View 4 stage hijau → Console Output bagian health check → GitHub Webhooks Recent Deliveries 200 | "Tanpa menekan Build Now, push ke main memicu webhook. Jenkins menjalankan 4 stage: checkout, uji sintaks, build dan deploy 2 replika, lalu health check lewat Nginx." |
| 7:15–7:40 | Penutup | README bagian tabel k6 & Jenkins | "Terima kasih." |

Tips: rekam per bagian lalu gabungkan, supaya kalau ada kesalahan cukup mengulang satu bagian.
