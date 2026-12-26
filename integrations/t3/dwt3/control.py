"""Client for Deep Work's same-user control channel (docs/LOCAL-CONTROL.md).

Requests are files in a private directory that the running app claims and answers. A timeout never retries a
mutation: the operation may have been applied, so callers read the state again before deciding.
"""
import json
import os
from pathlib import Path
import stat
import time
import uuid

DEFAULT_DIRECTORY = Path.home() / "Library/Application Support/Deep Work Control"


class ControlError(Exception):
    """The app is not running, is an older build, or the channel is not private."""


class ControlTimeout(ControlError):
    """No answer in time: a mutation may still have been applied."""


def _read_private(path, limit=1 << 20):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_size > limit:
            raise ControlError("Archivo del canal no válido")
        with os.fdopen(fd, "rb", closefd=False) as stream:
            return json.load(stream)
    finally:
        os.close(fd)


def request(payload, directory=DEFAULT_DIRECTORY, timeout=10.0):
    """Send one request and return the app's JSON answer (``ok``/``error`` plus data)."""
    directory = Path(directory)
    try:
        info = directory.lstat()
    except FileNotFoundError:
        raise ControlError("Deep Work no está abierto")
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise ControlError("Directorio de control no privado")
    try:
        endpoint = _read_private(directory / "endpoint.json", 4096)
        os.kill(int(endpoint["pid"]), 0)
    except (FileNotFoundError, ProcessLookupError, KeyError, ValueError):
        raise ControlError("Deep Work no está abierto")
    body = dict(payload, token=endpoint["token"])
    identity = str(uuid.uuid4()).upper()
    temporary, pending, response = (directory / (identity + suffix) for suffix in (".tmp", ".request", ".response"))
    data = json.dumps(body, ensure_ascii=False).encode()
    if len(data) > 65536:
        raise ControlError("Solicitud demasiado grande")
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
        os.rename(temporary, pending)
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if response.exists():
            result = _read_private(response)
            response.unlink()
            return result
        time.sleep(0.05)
    # Never claimed: withdraw it so it cannot run later. A claimed request is left alone (it may have applied).
    try:
        pending.unlink()
    except FileNotFoundError:
        pass
    else:
        raise ControlError("Deep Work no responde")
    raise ControlTimeout("Sin respuesta: la operación podría haberse aplicado; lee el estado antes de reintentar")


class DeepWork:
    """Typed helpers over ``request``. Each returns the app's answer; ``ok`` false carries ``error``."""

    def __init__(self, directory=DEFAULT_DIRECTORY, timeout=10.0):
        self.directory, self.timeout = Path(directory), timeout

    def call(self, operation, **fields):
        payload = {"operation": operation}
        payload.update({key: value for key, value in fields.items() if value is not None})
        return request(payload, self.directory, self.timeout)

    def status(self):
        return self.call("focus_status")

    def tasks(self):
        return self.call("focus_tasks")

    def sync(self):
        """Ask the app to read Notion and Todoist again now; it answers when the read ends. Origins are read in series,
        each request may take 30 s, and a read under way is awaited first: give it minutes, not seconds."""
        return request({"operation": "focus_sync"}, self.directory, max(self.timeout, 180.0))

    def start(self, minutes, objective="", kind="deep", task=None):
        # Starting writes the calendar block first, which may wait on Google: give it longer than other calls.
        payload = {"operation": "focus_start", "minutes": int(minutes), "objective": objective, "kind": kind}
        if task is not None:
            # Older apps must reject this request instead of silently starting a bare timer.
            payload.update(operation="focus_start_block", tasks=task if isinstance(task, list) else [task])
        return request(payload, self.directory, max(self.timeout, 30.0))

    def pause(self):
        return self.call("focus_pause")

    def resume(self):
        return self.call("focus_resume")

    def finish(self):
        return self.call("focus_finish")

    def sessions(self, start, end):
        return self.call("sessions", **{"from": start, "to": end})

    def read(self, session_id):
        return self.call("read", id=session_id)

    def save_note(self, session_id, note):
        """Write the session's note keeping its objective and type. A concurrent change is reported, never overwritten."""
        current = self.read(session_id)
        if not current.get("ok"):
            return current
        record = current["record"]
        return self.call("edit", id=session_id, version=record["version"], objective=record["objective"],
                         kind=record["kind"], note=note)
