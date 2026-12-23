"""Runs one command for at most so many seconds: past them it and everything it started are stopped, and the exit code is 124.

Used by `turno.sh`, which keeps every other checkout waiting meanwhile: a command that hangs must not keep the turn.
Each turn leaves a line in `~/Library/Logs/deep-work-turno.jsonl`, only in this Mac: who, how long it waited and what it worked on.
"""
import collections
import json
import os
from pathlib import Path
import resource
import signal
import statistics
import subprocess
import sys
import time

LOG = Path(os.environ.get('TURNO_LOG') or Path.home() / 'Library/Logs/deep-work-turno.jsonl')
# What a turn is doing: the first of these that any of its processes says.
KINDS = [('compilar', ('swift-frontend', 'swiftc', '/clang', '/ld ', 'actool')), ('simulador', ('xcodebuild', 'simctl')),
         ('medir', ('/bench', '/sample ', 'xctrace')), ('pruebas', ('/checks/', 'xctest', 'unittest'))]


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


def doing(root):
    lines = {}
    for line in subprocess.check_output(['ps', '-axo', 'pid=,command='], text=True, errors='replace').splitlines():
        pid, _, command = line.strip().partition(' ')
        lines[int(pid)] = command + ' '
    commands = [lines.get(pid, '') for pid in family(root)]
    return next((kind for kind, signs in KINDS if any(sign in command for command in commands for sign in signs)), 'otro')


def run(command, seconds, grace=10, spent=None, every=2):
    """`spent`: a counter that gets the seconds of each kind of work, looked at `every` so many."""
    process, end = subprocess.Popen(command), time.monotonic() + seconds
    while (left := end - time.monotonic()) > 0:
        begun = time.monotonic()
        try: return process.wait(min(left, every))
        except subprocess.TimeoutExpired: pass
        if spent is None: continue
        try: spent[doing(process.pid)] += time.monotonic() - begun
        except (OSError, subprocess.SubprocessError, ValueError): pass  # Only the account is lost.
    print(f'turno.sh: más de {seconds / 60:.0f} minutos; se para y se suelta el turno: {" ".join(command)}', file=sys.stderr, flush=True)
    pids = family(process.pid)
    stop(pids, signal.SIGTERM)
    try: process.wait(grace)
    except subprocess.TimeoutExpired: pass
    stop(pids, signal.SIGKILL)
    process.wait()
    return 124


def note(line, log=LOG):
    """One write: two turns never mix. Without it the turn goes on the same."""
    try:
        log.parent.mkdir(parents=True, exist_ok=True)
        with os.fdopen(os.open(log, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600), 'w') as file: file.write(json.dumps(line, ensure_ascii=False) + '\n')
    except OSError: pass


def summary(lines, now, hours):
    lines = [line for line in lines if line['fin'] > now - hours * 3600]
    if not lines: return f'Sin turnos en las últimas {hours:g} h.'
    worked, waited = sum(line['trabajo'] for line in lines), sorted(line['espera'] for line in lines)
    span = max(line['fin'] for line in lines) - min(line['fin'] - line['trabajo'] for line in lines)
    kinds, places = collections.Counter(), collections.defaultdict(list)
    for line in lines:
        kinds.update(line['en']); places[line['carpeta']].append(line)
    text = [f'{len(lines)} turnos, {worked / 60:.0f} min de trabajo (ocupado el {100 * worked / span:.0f} %) · espera: mediana {statistics.median(waited) / 60:.1f} min, peor {waited[-1] / 60:.1f}']
    text += [f'  {kind:<10} {spent / 60:6.1f} min' for kind, spent in kinds.most_common()]
    text += [f'  {sum(l["trabajo"] for l in own) / 60:6.1f} min en {len(own):3} · espera media {statistics.mean(l["espera"] for l in own) / 60:5.1f} · {place}'
             for place, own in sorted(places.items(), key=lambda item: -sum(l['trabajo'] for l in item[1]))]
    return '\n'.join(text)


def main(arguments):
    if arguments[0] == '--resumen':
        lines = [json.loads(line) for line in LOG.read_text().splitlines()] if LOG.exists() else []
        print(summary(lines, time.time(), float(arguments[1]) if len(arguments) > 1 else 24))
        return 0
    command, begun, spent = arguments[1:], time.time(), collections.Counter()
    try: queued = float(os.environ.pop('TURNO_DESDE').replace(',', '.'))
    except (KeyError, ValueError): queued = begun
    code = run(command, float(arguments[0]), spent=spent)
    code = code if code >= 0 else 128 - code  # Ended by a signal: as a shell says it.
    used = resource.getrusage(resource.RUSAGE_CHILDREN)
    ended = time.time()
    note({'fin': round(ended), 'espera': round(begun - queued, 1), 'trabajo': round(ended - begun, 1), 'cpu': round(used.ru_utime + used.ru_stime, 1),
          'en': {kind: round(value, 1) for kind, value in spent.items()}, 'codigo': code, 'carpeta': Path.cwd().name, 'orden': ' '.join(command)[:300]})
    return code


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
