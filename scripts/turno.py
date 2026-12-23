"""Runs one command for at most so many seconds: past them it and everything it started are stopped, and the exit code is 124.

Used by `turno.sh`. Two lanes for every checkout of this Mac: the first is always open; the second only while there is memory, power and
processor to spare, more of them if someone is at the Mac. One simulator at a time, and what measures runs alone. First come, first served.
Each turn leaves a line in `~/Library/Logs/deep-work-turno.jsonl`, only in this Mac: who, how long it waited and what it worked on.
"""
import collections
import fcntl
import json
import os
from pathlib import Path
import resource
import signal
import statistics
import subprocess
import sys
import tempfile
import time

LOG = Path(os.environ.get('TURNO_LOG') or Path.home() / 'Library/Logs/deep-work-turno.jsonl')
# What a turn is doing: the first of these that any of its processes says.
KINDS = [('compilar', ('swift-frontend', 'swiftc', '/clang', '/ld ', 'actool')), ('simulador', ('xcodebuild', 'simctl')),
         ('medir', ('/bench', '/sample ', 'xctrace')), ('pruebas', ('/checks/', 'xctest', 'unittest'))]


FOLDER = Path(os.environ.get('TURNO_CARPETA') or tempfile.gettempdir())
# The first lock is the one `lockf` took: a checkout with the old script and one with this respect each other.
LANES = ('deep-work-turno.lock', 'deep-work-turno-2.lock')
PHONE = 'deep-work-simulador.lock'
SIMULATOR = 'iPhone 17e'


def said(command):
    """The command and the text of the scripts it names: what it is going to do is written there."""
    text = [' '.join(command)]
    for word in command:
        try:
            path = Path(word)
            if path.is_file() and path.stat().st_size < 200_000: text.append(path.read_text(errors='ignore'))
        except (OSError, ValueError): pass
    return '\n'.join(text)


def needs(command):
    text = said(command)
    return {'phone': any(sign in text for sign in ('simctl', 'xcodebuild', 'ios/build.sh', 'ios/device.sh')),
            'alone': os.environ.get('TURNO_SOLO') == '1' or any(sign in text for sign in ('bench.py', 'xctrace'))}


def room():
    """Whether a second job fits now without getting in anyone's way."""
    def read(*command): return subprocess.run(command, capture_output=True, text=True, timeout=5).stdout
    try:
        # The load average counts who waits, and a simulator is a crowd that does little: what is left of the processor, over a second.
        free, spare = int(read('sysctl', '-n', 'kern.memorystatus_level')), int(read('iostat', '-n', '0', '-c', '2', '-w', '1').split()[-4])
        idle = next((int(line.split()[-1]) / 1e9 for line in read('ioreg', '-c', 'IOHIDSystem', '-d', '4', '-r').splitlines() if 'HIDIdleTime' in line), 0)
        if 'Battery Power' in read('pmset', '-g', 'batt'): return False
    except (OSError, ValueError, IndexError, subprocess.SubprocessError): return False
    return free >= 30 and spare >= 10 if idle > 300 else free >= 40 and spare >= 30


def take(name):
    """That lock, or None if someone has it."""
    file = open(FOLDER / name, 'a')
    try: fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError: file.close(); return None
    return file


def queue():
    """Who waits, in order: (ticket, what it needs). One whose process is gone does not count."""
    waiting = []
    for path in (FOLDER / 'deep-work-cola').glob('*.json'):
        try:
            ticket = json.loads(path.read_text()); os.kill(ticket['pid'], 0); waiting.append((path, ticket))
        except ProcessLookupError: path.unlink(missing_ok=True)
        except (OSError, ValueError): pass
    return sorted(waiting, key=lambda each: each[1]['since'])


def turn(command, since, room=room, every=1.0):
    """Waits for its lane. Returns the locks it holds; the lane is freed when they close, also if this process dies."""
    own, folder = needs(command), FOLDER / 'deep-work-cola'
    folder.mkdir(exist_ok=True)
    ticket = folder / f'{os.getpid()}.json'
    ticket.write_text(json.dumps({'pid': os.getpid(), 'since': since, **own}))
    try:
        while True:
            held = grant(own, [each for path, each in queue() if path != ticket and each['since'] < since], room)
            if held: return held
            time.sleep(every)
    finally: ticket.unlink(missing_ok=True)


def grant(own, before, room):
    """The locks to go now, or None. Whoever came before goes before, except one that waits for the simulator while another has it."""
    held = []
    def refuse():
        for file in held: file.close()
    if own['phone']:
        if not (phone := take(PHONE)): return None
        held.append(phone)
    elif any(each['phone'] for each in before):
        free = take(PHONE)
        if free: free.close()
        else: before = [each for each in before if not each['phone']]
    if before: return refuse()
    first = take(LANES[0])
    if first: held.append(first)
    if own['alone'] or not first:
        if own['alone'] and not first or not own['alone'] and not room(): return refuse()
        if not (second := take(LANES[1])): return refuse()
        held.append(second)
    return held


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
    held = turn(command, queued)
    lane = 'los dos' if needs(command)['alone'] else '1' if any(file.name.endswith(LANES[0]) for file in held) else '2'
    def leave(number, _):
        # Stopped from outside: nothing it started goes on without a turn.
        stop([pid for pid in family(os.getpid()) if pid != os.getpid()], signal.SIGTERM); sys.exit(128 + number)
    for number in (signal.SIGTERM, signal.SIGHUP): signal.signal(number, leave)
    begun = time.time()
    # Two at once make each slower: only what runs alone is judged by the clock.
    if needs(command)['alone']: os.environ.pop('DEEPWORK_TIMES', None)
    else: os.environ['DEEPWORK_TIMES'] = 'off'
    os.nice(10)
    try: code = run(command, float(arguments[0]), spent=spent)
    finally:
        if needs(command)['phone'] and not any(ticket['phone'] for _, ticket in queue()):
            # Starting it is the dearest thing there is: it stays for the next one that waits, and only then.
            subprocess.run(['xcrun', 'simctl', 'shutdown', SIMULATOR], capture_output=True)
        for file in held: file.close()
    code = code if code >= 0 else 128 - code  # Ended by a signal: as a shell says it.
    used = resource.getrusage(resource.RUSAGE_CHILDREN)
    ended = time.time()
    note({'fin': round(ended), 'espera': round(begun - queued, 1), 'trabajo': round(ended - begun, 1), 'cpu': round(used.ru_utime + used.ru_stime, 1),
          'en': {kind: round(value, 1) for kind, value in spent.items()}, 'codigo': code, 'carril': lane, 'carpeta': Path.cwd().name, 'orden': ' '.join(command)[:300]})
    return code


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
