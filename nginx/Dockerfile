# Nginx dibangun sebagai image sendiri: konfigurasi + file frontend di-COPY ke dalam image.
# Ini menghindari bind mount, sehingga pipeline Jenkins (Docker-out-of-Docker) tetap berjalan.
FROM nginx:1.29-alpine

COPY nginx/nginx.conf /etc/nginx/nginx.conf
COPY frontend/ /usr/share/nginx/html/

EXPOSE 80
