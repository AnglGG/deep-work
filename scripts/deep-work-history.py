#!/usr/bin/env python3
"""Request an exact history edit from the running Deep Work owner process."""
import argparse
import json
import os
from pathlib import Path
import stat
import time
import uuid


def read_private(path, limit=65536):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_size > limit:
            raise ValueError("Archivo del canal no válido")
        with os.fdopen(fd, "rb", closefd=False) as stream:
            return json.load(stream)
    finally:
        os.close(fd)


def request(directory, payload, timeout=10):
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise ValueError("Directorio de control no privado")
    endpoint = read_private(directory / "endpoint.json")
    os.kill(int(endpoint["pid"]), 0)
    payload = dict(payload, token=endpoint["token"])
    identity = str(uuid.uuid4()).upper()
    temporary, pending, response = (directory / (identity + suffix) for suffix in (".tmp", ".request", ".response"))
    data = json.dumps(payload, ensure_ascii=False).encode()
    if len(data) > 65536:
        raise ValueError("Solicitud demasiado grande")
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
            result = read_private(response)
            response.unlink()
            return result
        time.sleep(0.1)
    # It may have been claimed already. Never blindly retry an uncertain edit.
    raise TimeoutError("Sin respuesta: la operación podría haberse aplicado; lee de nuevo antes de reintentar")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=Path.home() / "Library/Application Support/Deep Work Control")
    parser.add_argument("operation", choices=("read", "edit", "register", "keep_calendar", "notch"))
    parser.add_argument("id", nargs="?")
    parser.add_argument("--version")
    parser.add_argument("--objective")
    parser.add_argument("--kind", choices=("deep", "shallow"))
    parser.add_argument("--note")
    parser.add_argument("--start", help="register: ISO 8601 con desfase, p. ej. 2026-11-10T13:05:00+01:00")
    parser.add_argument("--end")
    args = parser.parse_args()
    payload = {key: value for key, value in vars(args).items() if key != "directory" and value is not None}
    try:
        result = request(args.directory, payload)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0 if result.get("ok") else 1
    except (OSError, ValueError, KeyError, TimeoutError) as error:
        parser.exit(1, f"Control local: {error}\n")


if __name__ == "__main__":
    raise SystemExit(main())
