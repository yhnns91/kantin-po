// Uji beban k6 - Pre-Order Menu Kantin Kampus
// Dijalankan di dalam kontainer grafana/k6 yang terhubung ke network app-net:
//   docker compose --profile test run --rm k6
// Target default http://nginx (nama service Nginx di jaringan Docker), BUKAN localhost.

import http from "k6/http";
import { check, sleep } from "k6";

const BASE_URL = __ENV.BASE_URL || "http://nginx";
const PEAK_VUS = Number(__ENV.PEAK_VUS || 100);
const THINK_TIME = Number(__ENV.THINK_TIME || 0.1);

export const options = {
  // Ramp-up bertahap: pemanasan -> naik ke puncak -> tahan -> turun
  stages: [
    { duration: "15s", target: Math.round(PEAK_VUS * 0.3) },
    { duration: "30s", target: PEAK_VUS },
    { duration: "30s", target: PEAK_VUS },
    { duration: "15s", target: 0 },
  ],
  thresholds: {
    http_req_duration: ["p(95)<300"], // p95 latensi di bawah 300 ms
    http_req_failed: ["rate<0.01"],   // error di bawah 1%
  },
  summaryTrendStats: ["avg", "min", "med", "max", "p(90)", "p(95)"],
};

export default function () {
  const health = http.get(`${BASE_URL}/health`, { tags: { endpoint: "health" } });
  check(health, {
    "health status 200": (r) => r.status === 200,
    "ada header X-Handled-By": (r) => !!r.headers["X-Handled-By"],
  });

  const menu = http.get(`${BASE_URL}/menu`, { tags: { endpoint: "menu" } });
  check(menu, { "menu status 200": (r) => r.status === 200 });

  const orders = http.get(`${BASE_URL}/orders`, { tags: { endpoint: "orders" } });
  check(orders, { "orders status 200": (r) => r.status === 200 });

  sleep(THINK_TIME);
}
