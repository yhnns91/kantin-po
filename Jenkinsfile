// Jenkinsfile - CI/CD Pre-Order Menu Kantin Kampus
// Dipicu otomatis oleh GitHub Webhook setiap ada push ke branch main.
// Jenkins berjalan di kontainer dengan /var/run/docker.sock dari host (Docker-out-of-Docker).

pipeline {
    agent any

    triggers {
        githubPush()            // "GitHub hook trigger for GITScm polling"
    }

    options {
        disableConcurrentBuilds()
        timeout(time: 20, unit: 'MINUTES')
    }

    environment {
        APP_NETWORK = 'kantin-po_app-net'   // nama network dari docker-compose.yml
        REPLICAS    = '2'
    }

    stages {
        stage('1. Checkout SCM') {
            steps {
                checkout scm
                sh 'git log -1 --pretty=format:"Commit %h oleh %an: %s"'
            }
        }

        stage('2. Syntax & Integrity Test') {
            steps {
                sh '''
                    set -e
                    echo "== Versi tool =="
                    docker version --format "Docker {{.Server.Version}}"
                    docker compose version

                    echo "== Validasi docker-compose.yml =="
                    docker compose config -q
                    echo "docker-compose.yml VALID"

                    echo "== Cek sintaks Python (py_compile) =="
                    if command -v python3 >/dev/null 2>&1; then
                        python3 -m py_compile backend/app.py
                    else
                        echo "python3 tidak ada di agent Jenkins -> cek di dalam image backend"
                        docker compose build backend
                        docker run --rm --entrypoint python kantin-po-backend:latest -m py_compile app.py
                    fi
                    echo "backend/app.py lolos py_compile"
                '''
            }
        }

        stage('3. Build & Scale Deploy') {
            steps {
                sh '''
                    set -e
                    docker compose up -d --build --remove-orphans --scale backend=${REPLICAS}
                    docker compose ps
                '''
            }
        }

        stage('4. Health Check Verification') {
            steps {
                sh '''
                    set -e
                    echo "== curl -f ke endpoint Nginx (http://nginx/health di network ${APP_NETWORK}) =="
                    docker run --rm --network ${APP_NETWORK} curlimages/curl:latest \
                        -fsS --retry 15 --retry-all-errors --retry-delay 2 http://nginx/health
                    echo ""

                    echo "== Cek distribusi Round Robin (header X-Handled-By) =="
                    docker run --rm --network ${APP_NETWORK} --entrypoint sh curlimages/curl:latest -c '
                        for i in 1 2 3 4 5 6 7 8; do
                            curl -fsS -o /dev/null -D - http://nginx/health | tr -d "\\r" | grep -i "^x-handled-by"
                        done' | tee handled_by.txt

                    JUMLAH=$(cut -d" " -f2 handled_by.txt | sort -u | wc -l)
                    echo "Replika berbeda yang menjawab: ${JUMLAH}"
                    if [ "${JUMLAH}" -lt 2 ]; then
                        echo "GAGAL: load balancing belum membagi ke >= 2 replika"
                        exit 1
                    fi
                '''
            }
        }
    }

    post {
        success {
            echo 'Deploy BERHASIL: aplikasi aktif di http://localhost:8088'
        }
        failure {
            sh 'docker compose logs --tail=60 || true'
        }
        always {
            sh 'docker compose ps || true'
        }
    }
}
