"""T3 Code through its own `t3` command line: starting the closing thread and messaging it.

The `t3` CLI (installed by the desktop app in ~/.t3/bin) talks to the running server with this machine's local
credentials, so Deep Work needs no pairing. Its HTTP API changed between versions; the CLI is T3's stable surface.
"""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import shutil
import subprocess
import urllib.error
import urllib.parse
import urllib.request

HOSTED_APP = "https://app.t3.codes"
DEFAULT_URL = os.environ.get("T3CODE_URL", "http://127.0.0.1:%s" % os.environ.get("T3CODE_PORT", "3773"))
TIMEOUT = 90


class T3Error(Exception):
    def __init__(self, message, unavailable=False):
        super().__init__(message)
        self.unavailable = unavailable  # The t3 command is missing or T3 Code isn't running: open T3 and retry.


def _now():
    return datetime.now(timezone.utc)


def _iso(value):
    return value.isoformat().replace("+00:00", "Z")


def _parse(stamp):
    try:
        return datetime.fromisoformat(str(stamp).replace("Z", "+00:00"))
    except ValueError:
        return None


def cli_path():
    """``DEEP_WORK_T3_CLI``, else the launcher T3 Code writes (~/.t3/bin/t3), else ``t3`` on PATH."""
    configured = os.environ.get("DEEP_WORK_T3_CLI")
    if configured:
        return configured
    home = Path(os.environ.get("T3CODE_HOME") or Path.home() / ".t3")
    default = home / "bin" / "t3"
    return str(default) if default.exists() else shutil.which("t3")


def descriptor(base_url=DEFAULT_URL):
    """T3's public environment descriptor (no credential), or None when the server doesn't answer."""
    try:
        with urllib.request.urlopen(base_url.rstrip("/") + "/.well-known/t3/environment", timeout=2) as response:
            return json.loads(response.read() or b"{}")
    except (urllib.error.URLError, OSError, ValueError):
        return None


def thread_link(environment_id, thread_id):
    """T3's own thread link (what its CLI prints): it opens the thread in the desktop app."""
    quote = lambda value: urllib.parse.quote(str(value), safe="")
    return "%s/threads/%s/%s" % (HOSTED_APP, quote(environment_id), quote(thread_id))


class Client:
    def __init__(self, cli=None, run=subprocess.run):
        self.cli = cli or cli_path()
        if not self.cli:
            raise T3Error("No encuentro el comando t3: abre T3 Code una vez para que lo instale.", unavailable=True)
        self.run = run

    def _call(self, *args, stdin=None):
        try:
            done = self.run([self.cli, *args, "--json"], input=stdin, capture_output=True, text=True, timeout=TIMEOUT)
        except FileNotFoundError:
            raise T3Error("No encuentro el comando t3 (%s): abre T3 Code una vez." % self.cli, unavailable=True) from None
        except subprocess.TimeoutExpired:
            raise T3Error("T3 no respondió en %s s" % TIMEOUT) from None
        if done.returncode != 0:
            detail = (done.stderr or done.stdout or "").strip().splitlines()
            message = detail[-1][:240] if detail else "salida %s" % done.returncode
            down = descriptor() is None
            raise T3Error("T3 Code no está abierto." if down else "T3: %s" % message, unavailable=down)
        try:
            return json.loads(done.stdout or "null")
        except ValueError:
            raise T3Error("T3 devolvió una respuesta inesperada") from None

    def find_thread(self, project_path, title, since):
        """A thread with this exact title created at or after ``since`` (one an interrupted start left behind):
        ``{"threadId", "link"}`` or None."""
        threads = self._call("thread", "list", "--project", project_path) or []
        floor = _parse(since)
        for thread in threads:
            created = _parse(thread.get("createdAt"))
            if thread.get("title") == title and created and floor and created >= floor:
                return {"threadId": thread.get("threadId"), "link": thread.get("link")}
        return None

    def start_thread(self, project_path, title, prompt, model=None):
        """Start a thread in the project at ``project_path`` with ``prompt`` as its first message:
        ``{"threadId", "link"}``."""
        args = ["thread", "start", project_path, "-", "--title", title]
        if model and model.get("instanceId") and model.get("model"):
            args += ["--provider", model["instanceId"], "--model", model["model"]]
            for key, value in (model.get("options") or {}).items():
                args += ["--option", "%s=%s" % (key, value)]
        launched = self._call(*args, stdin=prompt) or {}
        if not launched.get("threadId"):
            raise T3Error("T3 no devolvió el hilo creado")
        return {"threadId": launched["threadId"], "link": launched.get("link")}

    def send(self, thread_id, prompt):
        """Queue ``prompt`` as the thread's next turn (a busy thread gets it when it finishes)."""
        self._call("thread", "send", thread_id, "-", stdin=prompt)

    def has_message(self, thread_id, marker, latest=30):
        """Whether one of the thread's latest messages contains ``marker`` (a turn already delivered)."""
        shown = self._call("thread", "show", thread_id, "--messages", str(latest)) or {}
        return any(marker in (item.get("text") or "") for item in shown.get("messages") or [])
