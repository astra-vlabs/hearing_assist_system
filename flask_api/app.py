"""
Flask API for SoundBridge AI
- Receives audio events from the Python Listener and broadcasts via WebSocket
- Persists every event to a local SQLite database (flask_api/data/soundbridge.db)
- Groups events into conversations (5-minute inactivity gap = new conversation)
- Exposes REST endpoints for conversation history, export, and deletion
"""

import os
import sqlite3
import time
import logging
from collections import deque
from datetime import datetime
from pathlib import Path

from flask import Flask, request, jsonify, make_response
from flask_socketio import SocketIO, emit
from flask_cors import CORS

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
    handlers=[
        logging.FileHandler("api_server.log"),
        logging.StreamHandler(),
    ],
)
logger = logging.getLogger(__name__)

app = Flask(__name__)
app.config["SECRET_KEY"] = os.environ.get("SECRET_KEY", "soundbridge_secret")

CORS(app)
socketio = SocketIO(app, cors_allowed_origins="*", ping_interval=25, ping_timeout=60)

# In-memory ring buffer (for WebSocket catch-up on reconnect)
MAX_EVENTS = 100
event_buffer: deque = deque(maxlen=MAX_EVENTS)
connected_clients: int = 0
start_time: float = time.time()

REQUIRED_FIELDS = {"event_id", "timestamp", "type", "message", "urgency"}

# ---------------------------------------------------------------------------
# SQLite persistence
# ---------------------------------------------------------------------------

DB_PATH = Path("data/soundbridge.db")
CONVERSATION_GAP_SECS = 300  # 5-minute inactivity gap → new conversation

# In-process conversation state (safe under eventlet cooperative threading)
_current_conv_id: int | None = None
_last_event_dt: datetime | None = None


def get_db() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init_db():
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    with get_db() as conn:
        conn.executescript("""
            CREATE TABLE IF NOT EXISTS conversations (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                started_at  TEXT NOT NULL,
                ended_at    TEXT,
                event_count INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS events (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                conversation_id INTEGER NOT NULL,
                event_id        TEXT NOT NULL,
                type            TEXT NOT NULL,
                message         TEXT NOT NULL,
                urgency         TEXT NOT NULL,
                confidence      REAL NOT NULL,
                timestamp       TEXT NOT NULL,
                received_at     TEXT NOT NULL,
                FOREIGN KEY (conversation_id) REFERENCES conversations(id)
            );
        """)


def _get_or_create_conversation(received_at: str) -> int:
    global _current_conv_id, _last_event_dt

    now_dt = datetime.fromisoformat(received_at)

    if _last_event_dt is not None:
        gap = (now_dt - _last_event_dt).total_seconds()
        if gap > CONVERSATION_GAP_SECS and _current_conv_id is not None:
            # Close old conversation
            with get_db() as conn:
                conn.execute(
                    "UPDATE conversations SET ended_at=? WHERE id=?",
                    (_last_event_dt.isoformat(), _current_conv_id),
                )
            _current_conv_id = None

    if _current_conv_id is None:
        with get_db() as conn:
            cur = conn.execute(
                "INSERT INTO conversations (started_at) VALUES (?)", (received_at,)
            )
            _current_conv_id = cur.lastrowid

    _last_event_dt = now_dt
    return _current_conv_id


def _persist_event(event: dict, conv_id: int):
    with get_db() as conn:
        conn.execute(
            """INSERT INTO events
               (conversation_id, event_id, type, message, urgency, confidence, timestamp, received_at)
               VALUES (?,?,?,?,?,?,?,?)""",
            (
                conv_id,
                event["event_id"],
                event["type"],
                event["message"],
                event["urgency"],
                event.get("confidence", 0.0),
                event["timestamp"],
                event["received_at"],
            ),
        )
        conn.execute(
            "UPDATE conversations SET event_count = event_count + 1 WHERE id=?",
            (conv_id,),
        )


# ---------------------------------------------------------------------------
# REST — events
# ---------------------------------------------------------------------------

@app.route("/")
def index():
    return jsonify({
        "service": "SoundBridge AI API",
        "version": "2.0.0",
        "status": "online",
    })


@app.route("/api/audio_event", methods=["POST"])
def receive_audio_event():
    if not request.is_json:
        return jsonify({"error": "Content-Type must be application/json"}), 400

    event = request.get_json()
    missing = REQUIRED_FIELDS - set(event.keys())
    if missing:
        return jsonify({"error": f"Missing fields: {missing}"}), 400

    event["received_at"] = datetime.now().isoformat()
    event_buffer.append(event)

    # Persist to DB
    try:
        conv_id = _get_or_create_conversation(event["received_at"])
        _persist_event(event, conv_id)
    except Exception as exc:
        logger.warning(f"DB write failed: {exc}")

    socketio.emit("audio_event", event)
    logger.info(f"[{event['type']}] [{event['urgency']}] {event['message'][:40]}")
    return jsonify({"status": "ok", "event_id": event["event_id"]}), 200


@app.route("/api/status", methods=["GET"])
def get_status():
    return jsonify({
        "status": "running",
        "uptime_seconds": int(time.time() - start_time),
        "connected_clients": connected_clients,
        "buffered_events": len(event_buffer),
    })


@app.route("/api/recent_events", methods=["GET"])
def get_recent_events():
    limit = request.args.get("limit", default=10, type=int)
    event_type = request.args.get("type", default=None)
    urgency = request.args.get("urgency", default=None)

    events = list(event_buffer)
    if event_type:
        events = [e for e in events if e.get("type") == event_type]
    if urgency:
        events = [e for e in events if e.get("urgency") == urgency]

    return jsonify({
        "events": events[-limit:],
        "total": len(events[-limit:]),
        "filtered_by": {k: v for k, v in {"type": event_type, "urgency": urgency}.items() if v},
    })


# ---------------------------------------------------------------------------
# REST — conversations
# ---------------------------------------------------------------------------

@app.route("/api/conversations", methods=["GET"])
def list_conversations():
    with get_db() as conn:
        rows = conn.execute(
            "SELECT * FROM conversations ORDER BY started_at DESC"
        ).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/conversations/<int:conv_id>", methods=["GET"])
def get_conversation(conv_id):
    with get_db() as conn:
        row = conn.execute(
            "SELECT * FROM conversations WHERE id=?", (conv_id,)
        ).fetchone()
    if row is None:
        return jsonify({"error": "Not found"}), 404
    return jsonify(dict(row))


@app.route("/api/conversations/<int:conv_id>/events", methods=["GET"])
def get_conversation_events(conv_id):
    with get_db() as conn:
        rows = conn.execute(
            "SELECT * FROM events WHERE conversation_id=? ORDER BY timestamp ASC",
            (conv_id,),
        ).fetchall()
    return jsonify([dict(r) for r in rows])


@app.route("/api/conversations/<int:conv_id>", methods=["DELETE"])
def delete_conversation(conv_id):
    with get_db() as conn:
        conn.execute("DELETE FROM events WHERE conversation_id=?", (conv_id,))
        conn.execute("DELETE FROM conversations WHERE id=?", (conv_id,))
    return jsonify({"status": "deleted", "id": conv_id})


# ---------------------------------------------------------------------------
# REST — export
# ---------------------------------------------------------------------------

@app.route("/api/conversations/<int:conv_id>/export/txt", methods=["GET"])
def export_txt(conv_id):
    conv, entries = _load_for_export(conv_id)
    if conv is None:
        return jsonify({"error": "Not found"}), 404

    buf = [
        "SoundBridge AI — Conversation Export",
        f"Started  : {conv['started_at']}",
        f"Ended    : {conv.get('ended_at', 'ongoing')}",
        f"Events   : {conv['event_count']}",
        "=" * 60,
        "",
    ]
    for e in entries:
        ts = e["timestamp"][11:19]  # HH:MM:SS
        if e["type"] == "speech":
            buf.append(f"[{ts}] {e['message']}")
        else:
            buf.append(f"[{ts}] ({e['type'].upper()}) {e['message']}")

    resp = make_response("\n".join(buf))
    resp.headers["Content-Type"] = "text/plain; charset=utf-8"
    resp.headers["Content-Disposition"] = f'attachment; filename="conversation_{conv_id}.txt"'
    return resp


@app.route("/api/conversations/<int:conv_id>/export/srt", methods=["GET"])
def export_srt(conv_id):
    conv, entries = _load_for_export(conv_id)
    if conv is None:
        return jsonify({"error": "Not found"}), 404

    lines = []
    for idx, e in enumerate(entries, start=1):
        try:
            dt = datetime.fromisoformat(e["timestamp"])
            end = dt.replace(second=dt.second + 3) if dt.second < 57 else dt
            lines += [
                str(idx),
                f"{_srt_ts(dt)} --> {_srt_ts(end)}",
                e["message"],
                "",
            ]
        except Exception:
            pass

    resp = make_response("\n".join(lines))
    resp.headers["Content-Type"] = "text/plain; charset=utf-8"
    resp.headers["Content-Disposition"] = f'attachment; filename="conversation_{conv_id}.srt"'
    return resp


def _load_for_export(conv_id: int):
    with get_db() as conn:
        conv = conn.execute("SELECT * FROM conversations WHERE id=?", (conv_id,)).fetchone()
        if conv is None:
            return None, []
        events = conn.execute(
            "SELECT * FROM events WHERE conversation_id=? ORDER BY timestamp ASC",
            (conv_id,),
        ).fetchall()
    return dict(conv), [dict(e) for e in events]


def _srt_ts(dt: datetime) -> str:
    return f"{dt.hour:02d}:{dt.minute:02d}:{dt.second:02d},000"


# ---------------------------------------------------------------------------
# WebSocket
# ---------------------------------------------------------------------------

@socketio.on("connect")
def handle_connect():
    global connected_clients
    connected_clients += 1
    logger.info(f"Client connected ({connected_clients} total)")


@socketio.on("disconnect")
def handle_disconnect():
    global connected_clients
    connected_clients = max(0, connected_clients - 1)
    logger.info(f"Client disconnected ({connected_clients} total)")


@socketio.on("client_ready")
def handle_client_ready(data):
    client_id = data.get("client_id", "unknown")
    logger.info(f"Client ready: {client_id}")
    for event in list(event_buffer)[-5:]:
        emit("audio_event", event)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

if __name__ == "__main__":
    init_db()
    host = os.environ.get("HOST", "0.0.0.0")
    port = int(os.environ.get("PORT", 5000))
    logger.info(f"Starting SoundBridge AI API on {host}:{port}")
    socketio.run(app, host=host, port=port, debug=False, allow_unsafe_werkzeug=True)
