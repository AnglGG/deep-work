"""The bridge's own state: per-session closing status and results, settings and the T3 credential.

Deep Work stays the owner of sessions; this file only remembers what the bridge and the closing skill did with them.
Everything lives in a private folder (0700, files 0600) and is written atomically under a lock.
"""
import contextlib
import fcntl
import json
import os
from pathlib import Path
import tempfile

DEFAULT_HOME = Path.home() / "Library/Application Support/Deep Work T3"
SCHEMA = "deep-work-t3/1"
CLOSE_STATES = ("pending", "launching", "launched", "failed", "done", "skipped")
DEFAULT_SETTINGS = {
    "autoClose": True,
    # Sessions shorter than this are not closed automatically (still listed, closable by hand).
    "minCloseMinutes": 10,
    "closeProjectPath": str(Path.home() / "Developer/t3-workspaces/personal"),
    "model": {"instanceId": "claudeAgent", "model": "claude-opus-5-5"},
    "runtimeMode": "full-access",
}


def _private_dir(path):
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def _write_json(path, value):
    fd, name = tempfile.mkstemp(dir=path.parent, prefix=".tmp-", suffix=".json")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(value, stream, ensure_ascii=False, indent=1)
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(name, 0o600)
        os.replace(name, path)
    except BaseException:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(name)
        raise


class Store:
    def __init__(self, home=DEFAULT_HOME):
        self.home = Path(home)
        self.path = self.home / "state.json"
        self.auth_path = self.home / "auth.json"

    @contextlib.contextmanager
    def _locked(self):
        _private_dir(self.home)
        with open(self.home / "state.lock", "a+") as lock:
            os.chmod(lock.name, 0o600)
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(lock, fcntl.LOCK_UN)

    def _load(self):
        try:
            with open(self.path, encoding="utf-8") as stream:
                value = json.load(stream)
        except FileNotFoundError:
            value = {}
        except (OSError, ValueError):
            # A damaged file is kept aside, never silently overwritten.
            os.replace(self.path, self.path.with_suffix(".damaged.json"))
            value = {}
        if not isinstance(value, dict):
            value = {}
        value["schema"] = SCHEMA
        value.setdefault("settings", {})
        value.setdefault("sessions", {})
        return value

    def read(self):
        with self._locked():
            return self._load()

    def update(self, change):
        """Apply ``change(state)`` under the lock and save; returns what ``change`` returned."""
        with self._locked():
            state = self._load()
            result = change(state)
            _write_json(self.path, state)
            return result

    def settings(self):
        merged = dict(DEFAULT_SETTINGS)
        merged.update(self.read()["settings"])
        return merged

    def set_settings(self, **values):
        allowed = {key: value for key, value in values.items() if key in DEFAULT_SETTINGS and value is not None}

        def change(state):
            state["settings"].update(allowed)
            merged = dict(DEFAULT_SETTINGS)
            merged.update(state["settings"])
            return merged
        return self.update(change)

    def session(self, session_id):
        return self.read()["sessions"].get(session_id, {})

    def patch_session(self, session_id, **fields):
        def change(state):
            entry = state["sessions"].setdefault(session_id, {})
            for key, value in fields.items():
                if value is None:
                    entry.pop(key, None)
                else:
                    entry[key] = value
            return dict(entry)
        return self.update(change)

    def set_close(self, session_id, status, expect=None, unchanged=None, **details):
        """Move a session's closing to ``status``. With ``expect``, only from those states; with ``unchanged``, only if
        the closing is still exactly that one (as read before deciding). Returns None when refused."""
        if status not in CLOSE_STATES:
            raise ValueError(status)

        def change(state):
            entry = state["sessions"].setdefault(session_id, {})
            current = entry.get("close", {}).get("status")
            if expect is not None and current not in expect:
                return None
            if unchanged is not None and entry.get("close", {}) != unchanged:
                return None
            close = {key: value for key, value in details.items() if value is not None}
            close["status"] = status
            entry["close"] = close
            return dict(entry)
        return self.update(change)

    def save_launcher(self, path):
        """Where Deep Work (T3CloseTrigger) and the skills find this bridge's launcher. Written only when it changes."""
        _private_dir(self.home)
        target = self.home / "launcher"
        try:
            if target.read_text(encoding="utf-8").strip() == str(path):
                return
        except OSError:
            pass
        fd, name = tempfile.mkstemp(dir=self.home, prefix=".tmp-")
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write(str(path) + "\n")
        os.chmod(name, 0o600)
        os.replace(name, target)

    # Credential for T3's HTTP API (pairing). Stored apart, 0600, never logged.
    def credential(self):
        try:
            with open(self.auth_path, encoding="utf-8") as stream:
                value = json.load(stream)
            return value if isinstance(value, dict) and value.get("accessToken") else None
        except FileNotFoundError:
            return None

    def save_credential(self, credential):
        with self._locked():
            _private_dir(self.home)
            _write_json(self.auth_path, credential)

    def mark_credential(self, token, rejected_at):
        """Set (or clear, with None) ``rejectedAt`` on the stored credential only if it is still ``token``'s."""
        with self._locked():
            credential = self.credential()
            if not credential or credential.get("accessToken") != token or credential.get("rejectedAt") == rejected_at:
                return False
            if rejected_at:
                credential["rejectedAt"] = rejected_at
            else:
                credential.pop("rejectedAt", None)
            _write_json(self.auth_path, credential)
            return True

    def claim_notice(self, session_id, key):
        """True the first time ``key`` (one failed attempt) is claimed for this session's closing: notify once."""
        def change(state):
            close = state["sessions"].get(session_id, {}).get("close")
            if not isinstance(close, dict) or close.get("noticeFor") == key:
                return False
            close["noticeFor"] = key
            return True
        return self.update(change)

    def closing_threads(self):
        """Thread ids of the closings this bridge opened in T3 (not work of the session being closed)."""
        return {entry["close"]["threadId"] for entry in self.read()["sessions"].values()
                if isinstance(entry.get("close"), dict) and entry["close"].get("threadId")}

    def clear_credential(self):
        with self._locked(), contextlib.suppress(FileNotFoundError):
            self.auth_path.unlink()
