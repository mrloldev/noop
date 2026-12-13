#!/usr/bin/env python3
"""Relay between NOOP on the iPhone and a Grok bot.

The phone posts its snapshot to port 8790 and picks up writes. Grok Bot calls
port 8787 as a remote MCP connector. ngrok publishes that port over HTTPS.
The bearer token is the one NOOP shows on the Coach screen.
"""

from __future__ import annotations

import json
import os
import subprocess
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MCP_PORT = 8787
SYNC_PORT = 8790
STATE_PATH = Path.home() / "Library/Application Support/noop-grok/bridge.json"
MEAL_DEFAULTS = {"kcal": 2200, "protein": 160, "carbs": 220, "fat": 70, "fiber": 30}

TOOLS = [
    {
        "name": "read_fitness",
        "description": (
            "Read the iPhone's fitness snapshot: today's steps, sleep, calories in and out, "
            "foods and macros, weight, wake alarm, step and meal goals, sports, gym routines, "
            "and recent workouts. A gym routine may name the calendar day it is for."
        ),
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "set_step_goal",
        "description": "Set the daily step goal on the iPhone, in steps.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "goal": {"type": "integer", "minimum": 1000, "maximum": 40000},
            },
            "required": ["goal"],
            "additionalProperties": False,
        },
    },
    {
        "name": "set_meal_goals",
        "description": (
            "Set the daily meal goals on the iPhone. kcal, protein, carbs, fat, and fiber "
            "are grams except kcal. Omit a field to leave it unchanged."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "kcal": {"type": "integer", "minimum": 0, "maximum": 20000},
                "protein": {"type": "integer", "minimum": 0, "maximum": 2000},
                "carbs": {"type": "integer", "minimum": 0, "maximum": 2000},
                "fat": {"type": "integer", "minimum": 0, "maximum": 2000},
                "fiber": {"type": "integer", "minimum": 0, "maximum": 2000},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "set_wake_alarm",
        "description": "Set the iPhone wake alarm. Hour is 0-23 and minute is 0-59.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "enabled": {"type": "boolean"},
                "hour": {"type": "integer", "minimum": 0, "maximum": 23},
                "minute": {"type": "integer", "minimum": 0, "maximum": 59},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "set_gym_routines",
        "description": (
            "Prepare and set gym routines on the iPhone. Each routine has a name, exercises, "
            "and an optional day (YYYY-MM-DD). A day replaces only that day. A routine with no "
            "day replaces the unscheduled list and leaves dated routines in place. An empty list clears all."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "routines": {
                    "type": "array",
                    "maxItems": 20,
                    "items": {
                        "type": "object",
                        "properties": {
                            "name": {"type": "string"},
                            "day": {
                                "type": "string",
                                "description": "Calendar day YYYY-MM-DD. Omit for an unscheduled routine.",
                            },
                            "exercises": {
                                "type": "array",
                                "maxItems": 40,
                                "items": {"type": "string"},
                            },
                        },
                        "required": ["name", "exercises"],
                        "additionalProperties": False,
                    },
                },
            },
            "required": ["routines"],
            "additionalProperties": False,
        },
    },
]


def clamp(value, lo, hi):
    return max(lo, min(hi, int(value)))


def clip(text, limit):
    cleaned = " ".join(str(text).split())
    return cleaned[:limit]


def verdict(snapshot):
    steps = snapshot.get("steps")
    goal = snapshot.get("stepGoal") or 0
    if isinstance(steps, int) and goal > 0 and steps >= goal:
        return "done"
    return "notDone"


def clean_routines(raw):
    rows = []
    for item in (raw or [])[:20]:
        if not isinstance(item, dict):
            continue
        name = clip(item.get("name", ""), 80)
        exercises = []
        for line in (item.get("exercises") or [])[:40]:
            exercise = clip(line, 80)
            if exercise:
                exercises.append(exercise)
        if name and exercises:
            row = {"name": name, "exercises": exercises}
            day = clean_day(item.get("day"))
            if day:
                row["day"] = day
            rows.append(row)
    return rows


def merge_routines(existing, incoming):
    if not incoming:
        return []
    if all("day" not in row for row in incoming):
        dated = [row for row in existing if row.get("day")]
        return dated + list(incoming)
    days = {row["day"] for row in incoming if row.get("day")}
    replaces_undated = any("day" not in row for row in incoming)
    kept = []
    for row in existing:
        day = row.get("day")
        if day:
            if day not in days:
                kept.append(row)
        elif not replaces_undated:
            kept.append(row)
    return kept + list(incoming)


def clean_day(value):
    if not isinstance(value, str) or len(value) != 10:
        return None
    parts = value.split("-")
    if len(parts) != 3:
        return None
    year, month, day = parts
    if len(year) == 4 and len(month) == 2 and len(day) == 2 and year.isdigit() and month.isdigit() and day.isdigit():
        return value
    return None


class Bridge:
    def __init__(self):
        self.token = ""
        self.seq = 0
        self.snapshot = {}
        self.writes = []
        self.public_url = ""
        self.lock = threading.Lock()

    def load(self):
        try:
            data = json.loads(STATE_PATH.read_text())
        except (OSError, ValueError):
            return
        self.token = data.get("token") or ""
        self.seq = int(data.get("seq") or 0)
        self.snapshot = data.get("snapshot") if isinstance(data.get("snapshot"), dict) else {}
        self.writes = [w for w in data.get("writes") or [] if isinstance(w, dict)][-100:]

    def save(self):
        STATE_PATH.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "token": self.token,
            "seq": self.seq,
            "snapshot": self.snapshot,
            "writes": self.writes[-100:],
        }
        tmp = STATE_PATH.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(payload))
        os.chmod(tmp, 0o600)
        tmp.replace(STATE_PATH)

    def mcp_url(self):
        if not self.public_url:
            return ""
        return self.public_url.rstrip("/") + "/mcp"

    def remember_token(self, token):
        if not self.token:
            self.token = token
            self.save()
        return token == self.token

    def sync(self, token, applied_seq, snapshot):
        with self.lock:
            if not token or not self.remember_token(token):
                return 401, {"error": "unauthorized"}
            pending = [w for w in self.writes if int(w.get("seq") or 0) > applied_seq]
            if applied_seq >= self.seq and isinstance(snapshot, dict):
                self.snapshot = snapshot
                self.save()
            return 200, {"seq": self.seq, "url": self.mcp_url(), "writes": pending}

    def call_tool(self, name, args):
        args = args if isinstance(args, dict) else {}
        with self.lock:
            if not self.snapshot and name == "read_fitness":
                return _text("NOOP on the iPhone has not published a snapshot yet. Open the app and leave it in the foreground.", error=True)
            if name == "read_fitness":
                body = json.dumps(self.snapshot, indent=2, sort_keys=True)
                return _text(body)
            write = self._write(name, args)
            if write is None:
                return _text("That call needs the fields described for this tool.", error=True)
            self.seq += 1
            write["seq"] = self.seq
            write["name"] = name
            self.writes.append(write)
            self.writes = self.writes[-100:]
            self._apply_local(write)
            self.save()
            return _text("Saved. NOOP applies it on the iPhone within a few seconds while the app is open.\n"
                         + json.dumps(write, sort_keys=True))

    def _write(self, name, args):
        if name == "set_step_goal":
            goal = args.get("goal", args.get("steps"))
            if goal is None:
                return None
            return {"goal": clamp(goal, 1000, 40000)}
        if name == "set_meal_goals":
            write = {}
            for key, limit in (("kcal", 20000), ("protein", 2000), ("carbs", 2000), ("fat", 2000), ("fiber", 2000)):
                if args.get(key) is not None:
                    write[key] = clamp(args[key], 0, limit)
            return write or None
        if name == "set_wake_alarm":
            write = {}
            if "enabled" in args and args["enabled"] is not None:
                write["enabled"] = bool(args["enabled"])
            if args.get("hour") is not None:
                write["hour"] = clamp(args["hour"], 0, 23)
            if args.get("minute") is not None:
                write["minute"] = clamp(args["minute"], 0, 59)
            return write or None
        if name == "set_gym_routines":
            if "routines" not in args:
                return None
            return {"routines": clean_routines(args.get("routines"))}
        return None

    def _apply_local(self, write):
        snap = dict(self.snapshot)
        name = write["name"]
        if name == "set_step_goal":
            snap["stepGoal"] = write["goal"]
            snap["stepVerdict"] = verdict(snap)
        elif name == "set_meal_goals":
            goals = dict(snap.get("mealGoals") or MEAL_DEFAULTS)
            for key in ("kcal", "protein", "carbs", "fat", "fiber"):
                if key in write:
                    goals[key] = write[key]
            snap["mealGoals"] = goals
        elif name == "set_wake_alarm":
            alarm = dict(snap.get("alarm") or {"enabled": False, "hour": 7, "minute": 0})
            if "enabled" in write:
                alarm["enabled"] = write["enabled"]
            if "hour" in write:
                alarm["hour"] = write["hour"]
            if "minute" in write:
                alarm["minute"] = write["minute"]
            snap["alarm"] = alarm
        elif name == "set_gym_routines":
            snap["routines"] = merge_routines(snap.get("routines") or [], write["routines"])
        self.snapshot = snap


def _text(text, error=False):
    return {"content": [{"type": "text", "text": text}], "isError": error}


def bearer(header):
    if not header:
        return ""
    parts = header.split(None, 1)
    if len(parts) == 2 and parts[0].lower() == "bearer":
        return parts[1].strip()
    return ""


def handle_rpc(bridge, message, authorized):
    if not isinstance(message, dict):
        return 400, {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "Invalid request"}}
    method = message.get("method")
    req_id = message.get("id")
    if not authorized:
        return 401, {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32001, "message": "Unauthorized"}}
    if req_id is None and method:
        return 202, None
    params = message.get("params") if isinstance(message.get("params"), dict) else {}
    if method == "initialize":
        version = params.get("protocolVersion")
        if not isinstance(version, str) or not version:
            version = "2025-03-26"
        result = {
            "protocolVersion": version,
            "capabilities": {"tools": {"listChanged": False}},
            "serverInfo": {"name": "NOOP", "version": "1.0.0"},
            "instructions": (
                "This is the user's NOOP iPhone. read_fitness returns today's steps, sleep, "
                "calories, foods, weight, alarm, goals, sports, gym routines, and recent workouts. "
                "set_step_goal, set_meal_goals, and set_wake_alarm change those. "
                "set_gym_routines prepares gym routines, including a routine for a specific day."
            ),
        }
        return 200, {"jsonrpc": "2.0", "id": req_id, "result": result}
    if method == "ping":
        return 200, {"jsonrpc": "2.0", "id": req_id, "result": {}}
    if method == "tools/list":
        return 200, {"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}}
    if method == "tools/call":
        result = bridge.call_tool(params.get("name"), params.get("arguments"))
        return 200, {"jsonrpc": "2.0", "id": req_id, "result": result}
    return 200, {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": "Method not found"}}


class ConnectorHandler(BaseHTTPRequestHandler):
    bridge = None
    kind = ""

    def log_message(self, fmt, *args):
        return

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if self.kind == "sync" and path == "/tunnel":
            self._json(200, {"url": self.bridge.mcp_url()})
            return
        if self.kind == "mcp" and path in ("/", "/mcp", "/mcp/"):
            self.send_error(405)
            return
        self.send_error(404)

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        length = int(self.headers.get("Content-Length") or 0)
        if length < 0 or length > 1_000_000:
            self.send_error(413)
            return
        raw = self.rfile.read(length) if length else b"{}"
        try:
            body = json.loads(raw.decode() or "{}")
        except ValueError:
            self._json(400, {"error": "invalid json"})
            return
        token = bearer(self.headers.get("Authorization"))
        if self.kind == "sync" and path == "/sync":
            status, payload = self.bridge.sync(
                token, int(body.get("appliedSeq") or 0), body.get("snapshot"))
            self._json(status, payload)
            return
        if self.kind == "mcp" and path in ("/", "/mcp", "/mcp/"):
            authorized = bool(token) and token == self.bridge.token and bool(self.bridge.token)
            status, payload = handle_rpc(self.bridge, body, authorized)
            if payload is None:
                self.send_response(status)
                self.end_headers()
                return
            extra = {}
            if isinstance(body, dict) and body.get("method") == "initialize" and status == 200:
                extra["Mcp-Session-Id"] = "noop"
            self._json(status, payload, extra)
            return
        self.send_error(404)

    def _json(self, status, payload, extra=None):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        for key, value in (extra or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(data)


def read_public_url():
    try:
        with urllib.request.urlopen("http://127.0.0.1:4040/api/tunnels", timeout=1) as response:
            data = json.loads(response.read().decode())
    except (OSError, ValueError):
        return ""
    for tunnel in data.get("tunnels") or []:
        addr = str((tunnel.get("config") or {}).get("addr") or "")
        if tunnel.get("proto") == "https" and "8787" in addr:
            return tunnel.get("public_url") or ""
    return ""


def serve(bridge):
    mcp = ThreadingHTTPServer(("127.0.0.1", MCP_PORT), connector_handler("mcp", bridge))
    sync = ThreadingHTTPServer(("0.0.0.0", SYNC_PORT), connector_handler("sync", bridge))
    threading.Thread(target=mcp.serve_forever, daemon=True).start()
    threading.Thread(target=sync.serve_forever, daemon=True).start()
    return mcp, sync


def connector_handler(kind, bridge):
    class Handler(ConnectorHandler):
        pass
    Handler.kind = kind
    Handler.bridge = bridge
    return Handler


def main():
    bridge = Bridge()
    bridge.load()
    serve(bridge)
    publisher = subprocess.Popen(
        ["dns-sd", "-R", "NOOP Grok", "_noopgrok._tcp", "local", str(SYNC_PORT)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    url = read_public_url()
    ngrok = None
    if not url:
        ngrok = subprocess.Popen(
            ["ngrok", "http", str(MCP_PORT), "--log", "stdout"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(40):
            time.sleep(0.5)
            url = read_public_url()
            if url:
                break
    with bridge.lock:
        bridge.public_url = url
    print(f"mcp {bridge.mcp_url() or 'waiting'}", flush=True)
    print(f"sync 0.0.0.0:{SYNC_PORT}", flush=True)
    try:
        while True:
            time.sleep(2)
            found = read_public_url()
            if found and found != bridge.public_url:
                with bridge.lock:
                    bridge.public_url = found
                print(f"mcp {bridge.mcp_url()}", flush=True)
    except KeyboardInterrupt:
        pass
    finally:
        publisher.terminate()
        if ngrok is not None:
            ngrok.terminate()


if __name__ == "__main__":
    main()
