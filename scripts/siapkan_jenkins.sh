#!/usr/bin/env bash
# Menyalakan Jenkins dan memastikan Jenkins bisa menjalankan docker & docker compose.
# Pakai (dari folder proyek): bash scripts/siapkan_jenkins.sh
set -u
cd "$(dirname "$0")/.."
mkdir -p results
exec > >(tee results/log_siapkan_jenkins.txt) 2>&1
NAMA="${JENKINS_CONTAINER:-jenkins-server}"

echo "== 1. Menyalakan kontainer $NAMA =="
docker start "$NAMA" || { echo "GAGAL: kontainer $NAMA tidak ditemukan"; exit 1; }
sleep 5
docker ps --filter "name=$NAMA" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'

echo; echo "== 2. Docker di dalam Jenkins (lewat docker.sock) =="
if ! docker exec "$NAMA" docker version --format 'Docker server: {{.Server.Version}}'; then
  echo "GAGAL: Jenkins belum bisa memakai Docker host. Kirim pesan ini ke Claude."; exit 1
fi

echo; echo "== 3. Docker Compose di dalam Jenkins =="
if ! docker exec "$NAMA" docker compose version 2>/dev/null; then
  echo "Compose belum ada -> memasang plugin docker compose..."
  docker exec -u root "$NAMA" sh -c 'mkdir -p /usr/local/lib/docker/cli-plugins && curl -fsSL https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64 -o /usr/local/lib/docker/cli-plugins/docker-compose && chmod +x /usr/local/lib/docker/cli-plugins/docker-compose'
  docker exec "$NAMA" docker compose version || { echo "GAGAL memasang docker compose"; exit 1; }
fi

echo; echo "== 4. Alat lain =="
docker exec "$NAMA" git --version
docker exec "$NAMA" sh -c 'command -v python3 >/dev/null && python3 --version || echo "python3 tidak ada (tidak masalah: Jenkinsfile mengecek sintaks di dalam image backend)"'

echo; echo "== 5. Plugin Jenkins yang dibutuhkan =="
for p in git github workflow-aggregator pipeline-stage-view credentials; do
  if docker exec "$NAMA" sh -c "ls /var/jenkins_home/plugins/$p.jpi /var/jenkins_home/plugins/$p.hpi >/dev/null 2>&1"; then
    echo "  [ADA]   $p"; else echo "  [TIDAK] $p"; fi
done

echo; echo "SELESAI. Jenkins: http://localhost:8080"
