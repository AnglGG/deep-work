"""Local panel server: the panel's files and its JSON API, plus the watcher that opens closings in T3.

Bound to 127.0.0.1 only. Every API call needs this process's token (injected into the page) and a local Host, so
another site open in a browser cannot drive Deep Work. One instance per port: a second start sees the first and exits.
"""
from datetime import date
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import secrets
import threading
import urllib.parse
import urllib.request

from . import report
from .bridge import BridgeError

SERVICE = "deep-work-t3"
DEFAULT_PORT = 4766
PANEL = Path(__file__).resolve().parent.parent / "panel"
STATIC = {"/": ("index.html", "text/html; charset=utf-8"), "/panel.css": ("panel.css", "text/css; charset=utf-8"),
          "/panel.js": ("panel.js", "text/javascript; charset=utf-8")}
BODY_LIMIT = 32 * 1024


def running(port):
    """True when this service already answers on ``port``."""
    try:
        with urllib.request.urlopen("http://127.0.0.1:%d/api/health" % port, timeout=1) as response:
            return json.load(response).get("service") == SERVICE
    except (OSError, ValueError):
        return False


def make_handler(bridge, token, port):
    hosts = {"127.0.0.1:%d" % port, "localhost:%d" % port}
    origins = {"http://" + host for host in hosts}

    class Handler(BaseHTTPRequestHandler):
        server_version = "DeepWorkT3"
        sys_version = ""

        def log_message(self, *args):  # Quiet: requests may carry objectives; nothing is logged.
            pass

        def _send(self, status, body, content_type="application/json; charset=utf-8"):
            data = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Content-Security-Policy",
                             "default-src 'self'; style-src 'self' https://fonts.googleapis.com; "
                             "font-src https://fonts.gstatic.com; img-src 'self' data:; connect-src 'self'")
            self.end_headers()
            self.wfile.write(data)

        def _error(self, status, code, message):
            self._send(status, {"ok": False, "error": code, "message": message})

        def _local(self):
            if self.headers.get("Host") not in hosts:
                self._error(403, "forbidden", "Solo se admite el acceso local.")
                return False
            return True

        def _authorized(self):
            origin = self.headers.get("Origin")
            if origin is not None and origin not in origins:
                self._error(403, "forbidden", "Origen no permitido.")
                return False
            if not secrets.compare_digest(self.headers.get("X-Deep-Work-Token", ""), token):
                self._error(401, "unauthorized", "Recarga el panel.")
                return False
            return True

        def _run(self, call):
            try:
                self._send(200, dict({"ok": True}, **call()))
            except BridgeError as error:
                self._error(error.status, error.code, error.message)
            except Exception:  # Never leak a traceback to the page; the CLI shows details.
                self._error(500, "internal", "Error inesperado del puente.")

        def do_GET(self):
            if not self._local():
                return
            url = urllib.parse.urlsplit(self.path)
            if url.path == "/api/health":
                return self._send(200, {"service": SERVICE})
            if url.path in STATIC:
                name, content_type = STATIC[url.path]
                body = (PANEL / name).read_bytes()
                if name == "index.html":
                    body = body.replace(b"__DW_TOKEN__", token.encode())
                return self._send(200, body, content_type)
            if not url.path.startswith("/api/"):
                return self._error(404, "not_found", "No existe.")
            if not self._authorized():
                return
            query = urllib.parse.parse_qs(url.query)
            if url.path == "/api/state":
                return self._run(bridge.snapshot)
            if url.path == "/api/tasks":
                return self._run(lambda: {"tasks": bridge.tasks()})
            if url.path == "/api/week":
                def week():
                    raw = (query.get("date") or [None])[0]
                    try:
                        day = date.fromisoformat(raw) if raw else None
                    except ValueError:
                        raise BridgeError("invalid_fields", "Fecha no válida.")
                    value = report.week(bridge.deep_work, bridge.store, day)
                    if not value.get("ok"):
                        raise BridgeError(value.get("error", "failed"), "Deep Work no devolvió las sesiones.", 503)
                    return {"week": value}
                return self._run(week)
            self._error(404, "not_found", "No existe.")

        def do_POST(self):
            if not self._local() or not self._authorized():
                return
            if not (self.headers.get("Content-Type") or "").startswith("application/json"):
                return self._error(415, "json_only", "Solo JSON.")
            length = int(self.headers.get("Content-Length") or 0)
            if length > BODY_LIMIT:
                return self._error(413, "too_large", "Petición demasiado grande.")
            try:
                body = json.loads(self.rfile.read(length) or b"{}")
                if not isinstance(body, dict):
                    raise ValueError
            except ValueError:
                return self._error(400, "invalid_json", "JSON no válido.")
            parts = urllib.parse.urlsplit(self.path).path.strip("/").split("/")
            routes = {
                ("api", "focus", "start"): lambda: bridge.start(body.get("minutes"), body.get("objective", ""),
                                                                body.get("kind", "deep"), body.get("tasks", body.get("task")),
                                                                body.get("project"), "panel"),
                ("api", "focus", "pause"): lambda: bridge.control("pause", body.get("session")),
                ("api", "focus", "resume"): lambda: bridge.control("resume", body.get("session")),
                ("api", "focus", "finish"): lambda: bridge.control("finish", body.get("session")),
                ("api", "settings"): lambda: {"settings": bridge.settings(body)},
            }
            if tuple(parts) in routes:
                return self._run(routes[tuple(parts)])
            if len(parts) in (3, 4) and parts[:2] == ["api", "sessions"]:
                session_id, action = parts[2], (parts[3] if len(parts) == 4 else "")
                session_routes = {
                    "close": lambda: {"close": bridge.launch_close(session_id)},
                    "skip": lambda: {"session": bridge.skip(session_id)},
                    "project": lambda: {"session": bridge.set_project(session_id, body.get("project"))},
                }
                if action in session_routes:
                    return self._run(session_routes[action])
            self._error(404, "not_found", "No existe.")

    return Handler


def watch(bridge, stop, interval=5.0):
    """The watcher: a first check right away (a session that ended with the panel closed), then every ``interval``."""
    bridge.tick()
    while not stop.wait(interval):
        bridge.tick()


def serve(bridge, port=DEFAULT_PORT, ready=None):
    """Serve until interrupted. Returns False when another instance already serves ``port``."""
    token = secrets.token_urlsafe(24)
    try:
        server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(bridge, token, port))
    except OSError:
        if running(port):
            return False
        raise
    server.daemon_threads = True
    # «Terminar» answers with Deep Work's state at once; the closing opens beside it (and the watcher backs it up).
    bridge.background = lambda work: threading.Thread(target=work, daemon=True).start()
    stop = threading.Event()
    watcher = threading.Thread(target=watch, args=(bridge, stop), daemon=True)
    watcher.start()  # In the background: the panel answers at once even while a closing opens.
    if ready:
        ready(server)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        server.server_close()
    return True
