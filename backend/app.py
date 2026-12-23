"""
Backend REST API - Pre-Order Menu Kantin Kampus (Topik 6 UAS Cloud Computing).

Entitas  : menu (katalog) <-> orders (pesanan), relasi orders.menu_id -> menu.id
Workflow : Diterima -> Dimasak -> Siap Diambil (hanya boleh maju satu langkah)
Storage  : SQLite di Docker Named Volume (canteen-orders-data), mode WAL
"""
import os
import re
import socket
import sqlite3
from datetime import datetime, timezone

from flask import Flask, jsonify, request
from werkzeug.exceptions import HTTPException

app = Flask(__name__)
app.json.ensure_ascii = False

DB_PATH = os.environ.get("DB_PATH", "/data/canteen.db")
CONTAINER_ID = socket.gethostname()  # = 12 karakter awal Container ID Docker

VALID_STATUSES = ["Diterima", "Dimasak", "Siap Diambil"]
NEXT_STATUS = {"Diterima": "Dimasak", "Dimasak": "Siap Diambil"}  # Siap Diambil = status akhir
OPEN_TIME, CLOSE_TIME = "07:30", "16:00"  # jam operasional kantin (jam ambil yang diizinkan)

NIM_PATTERN = re.compile(r"^\d{8,15}$")
TIME_PATTERN = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")

# ID menu ditulis eksplisit agar pengisian awal aman walau banyak worker start bersamaan
DEFAULT_MENU = [
    (1, "Nasi Goreng Kantin", "Makanan", 15000, "Tersedia"),
    (2, "Ayam Geprek Sambal Bawang", "Makanan", 18000, "Tersedia"),
    (3, "Mie Tek-Tek Kuah", "Makanan", 14000, "Tersedia"),
    (4, "Nasi Telur Pontianak", "Makanan", 12000, "Tersedia"),
    (5, "Tahu Crispy Lada Garam", "Camilan", 10000, "Tersedia"),
    (6, "Es Teh Manis", "Minuman", 5000, "Tersedia"),
    (7, "Es Kopi Susu Aren", "Minuman", 12000, "Tersedia"),
    (8, "Air Mineral 600ml", "Minuman", 4000, "Tersedia"),
]

ORDER_SELECT = """
    SELECT o.*, m.name AS menu_name, m.category AS menu_category, m.price AS unit_price
    FROM orders o
    JOIN menu m ON o.menu_id = m.id
"""


def get_db():
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    conn = sqlite3.connect(DB_PATH, timeout=15)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL;")
    conn.execute("PRAGMA foreign_keys=ON;")
    return conn


def init_db():
    with get_db() as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS menu (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                category TEXT NOT NULL,
                price INTEGER NOT NULL,
                availability TEXT NOT NULL DEFAULT 'Tersedia'
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS orders (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_name TEXT NOT NULL,
                nim TEXT NOT NULL,
                menu_id INTEGER NOT NULL,
                quantity INTEGER NOT NULL CHECK(quantity > 0),
                pickup_time TEXT NOT NULL,
                notes TEXT DEFAULT '',
                total_price INTEGER NOT NULL,
                status TEXT NOT NULL DEFAULT 'Diterima',
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                FOREIGN KEY (menu_id) REFERENCES menu(id)
            )
            """
        )
        # INSERT OR IGNORE + ID tetap: menu tidak pernah tergandakan
        conn.executemany(
            "INSERT OR IGNORE INTO menu (id, name, category, price, availability) VALUES (?, ?, ?, ?, ?)",
            DEFAULT_MENU,
        )
        conn.commit()


def error(message, code):
    return jsonify({"error": message, "container_id": CONTAINER_ID}), code


def parse_int(value):
    """Menerima bilangan bulat (atau string angka). Menolak desimal, boolean, dan teks."""
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, str) and value.strip().isdigit():
        return int(value.strip())
    return None


def now_iso():
    return datetime.now(timezone.utc).isoformat()


@app.after_request
def attach_container_header(response):
    # Header pelacak replika: nilainya = ID kontainer backend yang melayani request
    response.headers["X-Handled-By"] = CONTAINER_ID
    return response


@app.errorhandler(HTTPException)
def handle_http_error(exc):
    # 404/405 dll. dikembalikan sebagai JSON, bukan halaman HTML
    return error(exc.description, exc.code)


@app.errorhandler(Exception)
def handle_unexpected_error(exc):
    app.logger.exception("Unhandled error")
    return error("Terjadi kesalahan pada server.", 500)


@app.route("/health", methods=["GET"])
@app.route("/api/health", methods=["GET"])
def health_check():
    try:
        with get_db() as conn:
            conn.execute("SELECT 1").fetchone()
        db_status = "ok"
    except sqlite3.Error:
        db_status = "error"
    code = 200 if db_status == "ok" else 503
    return jsonify({
        "status": "ok" if code == 200 else "degraded",
        "service": "canteen-po-backend",
        "database": db_status,
        "container_id": CONTAINER_ID,
    }), code


@app.route("/menu", methods=["GET"])
@app.route("/api/menu", methods=["GET"])
def get_menu():
    with get_db() as conn:
        rows = conn.execute("SELECT * FROM menu ORDER BY category, name").fetchall()
    return jsonify({"container_id": CONTAINER_ID, "data": [dict(row) for row in rows]}), 200


@app.route("/orders", methods=["GET"])
@app.route("/api/orders", methods=["GET"])
def get_orders():
    status_filter = request.args.get("status", "").strip()
    if status_filter and status_filter not in VALID_STATUSES:
        return error(f"Filter status tidak valid. Pilih salah satu: {', '.join(VALID_STATUSES)}.", 400)

    query, params = ORDER_SELECT, []
    if status_filter:
        query += " WHERE o.status = ?"
        params.append(status_filter)
    query += " ORDER BY o.id DESC"

    with get_db() as conn:
        rows = conn.execute(query, params).fetchall()
    return jsonify({"container_id": CONTAINER_ID, "data": [dict(row) for row in rows]}), 200


@app.route("/orders", methods=["POST"])
@app.route("/api/orders", methods=["POST"])
def create_order():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return error("Body harus berupa JSON object.", 400)

    customer_name = str(payload.get("customer_name", "")).strip()
    nim = str(payload.get("nim", "")).strip()
    pickup_time = str(payload.get("pickup_time", "")).strip()
    notes = str(payload.get("notes", "") or "").strip()
    menu_id = parse_int(payload.get("menu_id"))
    quantity = parse_int(payload.get("quantity"))

    if not customer_name or not nim or not pickup_time:
        return error("Nama pemesan, NIM, dan jam ambil wajib diisi.", 400)
    if not 2 <= len(customer_name) <= 100:
        return error("Nama pemesan harus 2 sampai 100 karakter.", 400)
    if not NIM_PATTERN.match(nim):
        return error("NIM harus berupa 8 sampai 15 digit angka.", 400)
    if not TIME_PATTERN.match(pickup_time):
        return error("Jam ambil harus berformat HH:MM, misalnya 12:00.", 400)
    if not OPEN_TIME <= pickup_time <= CLOSE_TIME:
        return error(f"Jam ambil harus di antara {OPEN_TIME} dan {CLOSE_TIME}.", 400)
    if menu_id is None or quantity is None:
        return error("menu_id dan quantity harus berupa bilangan bulat.", 400)
    if not 1 <= quantity <= 20:
        return error("Jumlah porsi harus antara 1 sampai 20.", 400)
    if len(notes) > 200:
        return error("Catatan maksimal 200 karakter.", 400)

    now = now_iso()
    with get_db() as conn:
        menu_item = conn.execute("SELECT * FROM menu WHERE id = ?", (menu_id,)).fetchone()
        if not menu_item:
            return error("Menu tidak ditemukan.", 404)
        if menu_item["availability"] != "Tersedia":
            return error(f"Menu '{menu_item['name']}' sedang tidak tersedia.", 400)

        total_price = menu_item["price"] * quantity
        cursor = conn.execute(
            """
            INSERT INTO orders (customer_name, nim, menu_id, quantity, pickup_time,
                                notes, total_price, status, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, 'Diterima', ?, ?)
            """,
            (customer_name, nim, menu_id, quantity, pickup_time, notes, total_price, now, now),
        )
        conn.commit()
        order_row = conn.execute(ORDER_SELECT + " WHERE o.id = ?", (cursor.lastrowid,)).fetchone()

    return jsonify({
        "message": "Pre-order berhasil dibuat.",
        "container_id": CONTAINER_ID,
        "data": dict(order_row),
    }), 201


@app.route("/orders/<int:order_id>/status", methods=["PUT", "PATCH"])
@app.route("/api/orders/<int:order_id>/status", methods=["PUT", "PATCH"])
def update_order_status(order_id):
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return error("Body harus berupa JSON object.", 400)
    new_status = str(payload.get("status", "")).strip()
    if new_status not in VALID_STATUSES:
        return error(f"Status tidak valid. Pilih salah satu: {', '.join(VALID_STATUSES)}.", 400)

    with get_db() as conn:
        existing = conn.execute("SELECT id, status FROM orders WHERE id = ?", (order_id,)).fetchone()
        if not existing:
            return error("Pesanan tidak ditemukan.", 404)

        current = existing["status"]
        allowed = NEXT_STATUS.get(current)
        if new_status != allowed:
            if allowed is None:
                return error(f"Pesanan sudah berstatus '{current}' (status akhir) dan tidak dapat diubah.", 400)
            return error(
                f"Transisi '{current}' -> '{new_status}' tidak diizinkan. "
                f"Status berikutnya yang valid: '{allowed}'.", 400)

        conn.execute("UPDATE orders SET status = ?, updated_at = ? WHERE id = ?",
                     (new_status, now_iso(), order_id))
        conn.commit()
        updated = conn.execute(ORDER_SELECT + " WHERE o.id = ?", (order_id,)).fetchone()

    return jsonify({
        "message": f"Status pesanan diperbarui: {current} -> {new_status}.",
        "container_id": CONTAINER_ID,
        "data": dict(updated),
    }), 200


@app.route("/orders/<int:order_id>", methods=["DELETE"])
@app.route("/api/orders/<int:order_id>", methods=["DELETE"])
def delete_order(order_id):
    with get_db() as conn:
        existing = conn.execute("SELECT id FROM orders WHERE id = ?", (order_id,)).fetchone()
        if not existing:
            return error("Pesanan tidak ditemukan.", 404)
        conn.execute("DELETE FROM orders WHERE id = ?", (order_id,))
        conn.commit()
    return jsonify({"message": f"Pesanan #{order_id} berhasil dihapus.", "container_id": CONTAINER_ID}), 200


init_db()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
