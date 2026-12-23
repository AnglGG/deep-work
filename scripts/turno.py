"""Runs one command for at most so many seconds: past them it and everything it started are stopped, and the exit code is 124.

Used by `turno.sh`, which keeps every other checkout waiting meanwhile: a command that hangs must not keep the turn.
"""
import os
import signal
import subprocess
import sys


def family(root):
    """`root` and every process under it, whatever group it is in."""
    children = {}
    for line in subprocess.check_output(['ps', '-axo', 'pid=,ppid='], text=True).splitlines():
        pid, parent = map(int, line.split())
        children.setdefault(parent, []).append(pid)
    found = [root]
    for pid in found: found += children.get(pid, [])
    return found


def stop(pids, how):
    for pid in pids:
        try: os.kill(pid, how)
        except ProcessLookupError: pass


def run(command, seconds, grace=10):
    process = subprocess.Popen(command)
    try: return process.wait(seconds)
    except subprocess.TimeoutExpired: pass
    print(f'turno.sh: más de {seconds / 60:.0f} minutos; se para y se suelta el turno: {" ".join(command)}', file=sys.stderr, flush=True)
    pids = family(process.pid)
    stop(pids, signal.SIGTERM)
    try: process.wait(grace)
    except subprocess.TimeoutExpired: pass
    stop(pids, signal.SIGKILL)
    process.wait()
    return 124


if __name__ == '__main__':
    code = run(sys.argv[2:], float(sys.argv[1]))
    sys.exit(code if code >= 0 else 128 - code)  # Ended by a signal: as a shell says it.
