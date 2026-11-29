import os
import time

import pymysql
from flask import Flask, jsonify, request

app = Flask(__name__)


def connect_db():
    """Open a new MySQL connection using environment variables."""
    return pymysql.connect(
        host=os.environ.get("DB_HOST", ""),
        user=os.environ.get("DB_USER", "taskflow"),
        password=os.environ.get("DB_PASS", ""),
        database=os.environ.get("DB_NAME", "taskflow"),
        connect_timeout=5,
        cursorclass=pymysql.cursors.DictCursor,
    )


def init_db():
    """Create the demo table, retrying while RDS finishes provisioning."""
    last_error = None
    for attempt in range(60):
        try:
            connection = connect_db()
            with connection.cursor() as cursor:
                cursor.execute(
                    """
                    CREATE TABLE IF NOT EXISTS tasks (
                        id INT AUTO_INCREMENT PRIMARY KEY,
                        title VARCHAR(200) NOT NULL,
                        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                    )
                    """
                )
            connection.commit()
            connection.close()
            print("Database schema ready after attempt", attempt + 1)
            return True
        except Exception as exc:  # noqa: BLE001 - demo retry loop
            last_error = exc
            print("Database not ready yet:", exc)
            time.sleep(5)
    print("Database initialisation failed:", last_error)
    return False


init_db()


def health_payload():
    try:
        connection = connect_db()
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1 AS ok")
            cursor.fetchone()
        connection.close()
        return (
            jsonify(
                status="ok",
                tier="application",
                service="taskflow-api",
                database="connected",
            ),
            200,
        )
    except Exception as exc:  # noqa: BLE001 - report the failure honestly
        return (
            jsonify(
                status="degraded",
                tier="application",
                service="taskflow-api",
                database="unreachable",
                error=str(exc),
            ),
            503,
        )


@app.get("/health")
@app.get("/api/health")
def health():
    return health_payload()


@app.get("/api/info")
def info():
    return jsonify(
        tier="application",
        service="taskflow-api",
        host=os.uname().nodename,
        db_host=os.environ.get("DB_HOST", ""),
    )


@app.get("/api/items")
def list_items():
    connection = connect_db()
    try:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, title, created_at
                FROM tasks
                ORDER BY id DESC
                LIMIT 50
                """
            )
            rows = cursor.fetchall()
            for row in rows:
                if row.get("created_at") is not None:
                    row["created_at"] = row["created_at"].isoformat(sep=" ")
    finally:
        connection.close()
    return jsonify(count=len(rows), items=rows)


@app.post("/api/items")
def create_item():
    payload = request.get_json(silent=True) or {}
    title = (payload.get("title") or "").strip()
    if not title:
        return jsonify(error="title is required"), 400
    if len(title) > 200:
        return jsonify(error="title must be 200 characters or fewer"), 400

    connection = connect_db()
    try:
        with connection.cursor() as cursor:
            cursor.execute("INSERT INTO tasks (title) VALUES (%s)", (title,))
            new_id = cursor.lastrowid
        connection.commit()
    finally:
        connection.close()

    return jsonify(id=new_id, title=title, status="created"), 201


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
