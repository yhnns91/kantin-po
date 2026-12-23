# Daftar Perbaikan Proyek kantin-po

Dokumen ini menjelaskan apa saja yang diubah dari versi awal dan alasannya. Bisa dibagikan ke anggota kelompok
supaya setiap orang tahu bagian mana yang berubah dan siapa yang meng-commit.

| No | File | Perubahan | Alasan | Commit oleh (saran) |
|---|---|---|---|---|
| 1 | `nginx/nginx.conf` (pindahan dari `nginx.conf`) | Tambah `resolver 127.0.0.11 valid=5s`, `zone`, `server backend:5000 resolve;`, `proxy_next_upstream`, header `X-Upstream-Addr`, log berisi replika tujuan | Versi lama hanya membaca IP backend sekali saat Nginx start. Setelah `--scale` atau `docker rm -f`, replika baru tidak dikenali (bisa 502) | Anggota Docker/Nginx/k6 |
| 2 | `nginx/Dockerfile` (baru) | Image Nginx sendiri yang berisi `nginx.conf` + folder `frontend` | Bind mount `./nginx.conf` gagal saat deploy dari kontainer Jenkins (Docker-out-of-Docker) | Anggota Docker/Nginx/k6 |
| 3 | `docker-compose.yml` | `name: kantin-po`, port `8088:80`, nginx di-build, network diberi nama tetap `kantin-po_app-net`, healthcheck backend, service `k6` (profile `test`) | Port 8080 bentrok dengan Jenkins; nama project/network harus tetap agar Jenkins dan k6 bisa menemukannya; rubrik meminta minimal 3 service | Anggota Docker/Nginx/k6 |
| 4 | `backend/app.py` | Transisi status hanya maju satu langkah; validasi `quantity` (tolak desimal/boolean), NIM angka 8–15 digit, jam ambil `HH:MM` 07:30–16:00, panjang nama & catatan, menu harus `Tersedia`; error 404/405/500 dalam JSON; `/health` cek database; seeding menu aman dari race condition | Rubrik menilai "alur status akurat" dan "validasi solid"; versi lama menerima `quantity: 2.5`, `pickup_time: "jam dua"`, lompatan `Diterima → Siap Diambil`, dan bisa menggandakan menu saat banyak replika start bersamaan | Anggota Backend |
| 5 | `backend/Dockerfile` | Jumlah worker Gunicorn bisa diatur (`GUNICORN_WORKERS`, default 1) | Agar kenaikan kapasitas saat replika ditambah terlihat jelas di uji k6 | Anggota Backend |
| 6 | `frontend/app.js` | Tombol "Reset ke Diterima" diganti teks "Selesai" | Alur status tidak boleh mundur | Anggota Frontend |
| 7 | `tests/stress_test.js` | Hapus BOM, `BASE_URL` default `http://nginx`, VU puncak bisa diatur (`PEAK_VUS`, default 100), tahap tahan beban 30 detik | k6 berjalan di dalam kontainer, jadi `localhost` menunjuk ke kontainer k6 sendiri, bukan Nginx | Anggota Docker/Nginx/k6 |
| 8 | `scripts/uji_k6.sh`, `scripts/cek_distribusi.sh` (baru) | Otomatisasi uji N replika dan cek distribusi `X-Handled-By` | Mempermudah pengujian dan demo video | Anggota Docker/Nginx/k6 |
| 9 | `Jenkinsfile` | Hapus BOM, `triggers { githubPush() }`, validasi compose + `py_compile` (fallback di dalam image bila agent tidak punya python3), deploy 2 replika, health check `curl -f http://nginx/health` dari kontainer curl di `app-net` + cek ≥ 2 replika menjawab | Versi lama memanggil `localhost:8080` dari dalam kontainer Jenkins, yang justru mengenai Jenkins sendiri | Jenkins CI/CD (Yohannes) |
| 10 | `README.md` | Ditulis ulang lengkap: anggota, arsitektur, diagram network & volume, endpoint, instalasi, data immunity, k6, tabel hasil, Jenkins | README lama terpotong di tengah dan belum ada tabel k6 & bagian Jenkins | Dokumentasi (Yohannes) |
| 11 | `.gitattributes`, `.gitignore`, `.dockerignore`, `scripts/ringkas_k6.py`, `docs/` (baru) | Akhir baris LF, abaikan file DB, pembuat tabel k6, dokumentasi | Script `.sh` dengan akhir baris CRLF (Windows) gagal dijalankan di Linux/Jenkins | Jenkins CI/CD & Dokumentasi (Yohannes) |
