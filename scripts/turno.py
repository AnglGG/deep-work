"""Runs one command for at most so many seconds: past them it and everything it started are stopped, and the exit code is 124.

Used by `turno.sh`. Five lanes for every checkout of this Mac: the first is for the simulator and for what runs alone; the others, while there is memory, power and
processor to spare, more for each one and more if someone is at the Mac. One simulator, and a second one while nobody is at the Mac; what measures runs
alone. First come, first served.
Each turn leaves a line in `~/Library/Logs/deep-work-turno.jsonl`, only in this Mac: who, how long it waited and what it worked on.
"""
import collections
import fcntl
import functools
import json
import os
from pathlib import Path
import plistlib
import re
import resource
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time

LOG = Path(os.environ.get('TURNO_LOG') or Path.home() / 'Library/Logs/deep-work-turno.jsonl')
# What gives a simulator away is its destination. `xcodebuild` alone only asks for the SDK, and one for `generic/platform=…`, simulator or phone, only
# compiles. One that builds a scheme and does not say for where is taken for a simulator.
SIMULATED = (r'simctl', r'-xctestrun\b', r'(?<!generic/)platform=iOS Simulator', r'xcodebuild\b(?!.*(?:generic/platform=|platform=macOS)).*-scheme\b')
# What a turn is doing: the first of these that any of its processes says.
KINDS = [('compilar', ('swift-frontend', 'swiftc', '/clang', '/ld ', 'actool', 'generic/platform=')), ('simulador', SIMULATED),
         ('medir', ('/bench', '/sample ', 'xctrace')), ('pruebas', ('/checks/', 'xctest', 'unittest'))]


FOLDER = Path(os.environ.get('TURNO_CARPETA') or tempfile.gettempdir())
# The first lock is the one `lockf` took: a checkout with the old script and one with this respect each other. `SIMULATOR` is of who has it, so two never
# share it, whoever starts them; `SECOND`, of who has its own lock and any other lane.
# Five since 23/12/2026: 89 turns had used 0.6 cores each of the ten, and waited 17 minutes for it.
LANES = ('deep-work-turno.lock', 'deep-work-turno-2.lock', 'deep-work-turno-3.lock', 'deep-work-turno-4.lock', 'deep-work-turno-5.lock')
BESIDE_PHONE = 3  # At most so many beside a simulator. It was one while each start of it, whole and from nothing, took the Mac for a minute.
PATIENCE = 600  # Seconds that one that runs alone waits for the Mac to empty by itself before it closes the way to the rest.
BORN = 90  # Seconds that a simulator takes the Mac when it starts: the same checks took 230 s without one being born and 726 s with it (23/12/2026).
CHARGE = 40  # Below this, on battery, nobody comes in; from here up, one at a time and no simulator.
LOOK = 15  # Seconds between looks at the power while it is what one waits for: there may be ten waiting, for hours, on battery.
WARM = 600  # Seconds that the simulator stays on after its turn: starting it is the dearest thing there is.
OVERTAKEN = 1200  # Seconds that a long turn of the simulator lets the short ones by: one minute of flow waited 39 behind whole runs (24/12/2026).
SETTLE = 20  # Seconds from the last one that came in to the third: what it takes, its compilers and processes, does not show at once.
SIMULATOR = 'Turno 17e'  # Its own name: old copies of this script turned «iPhone 17e» off under whoever was using it.
SECOND = SIMULATOR + ' B'  # For those that say they take the one they are given (`GIVEN`): the rest have the name of the first written in them.
SECOND_LOCK = 'deep-work-simulador-b.lock'
GIVEN = 'TURNO_SIMULADOR'
FREE = 40  # Memory that has to be left, in %, for the second simulator to go in: it takes some 3 GB.
# Seconds without touching the Mac for the second simulator to go in. If someone comes back it ends what it was doing: in the slow cores it took four
# times as long, and with both working the Mac answered the same (24/12/2026).
AWAY = 120
FREE_HERE = 45  # With someone at the Mac, more memory, and only if it is already on: working beside it is not noticed, starting it is.
# `ios/build.sh` only compiles unless it is told a simulator (`DESTINO`) or to test.
PHONE = SIMULATED + (r'''DESTINO=(?!["']?generic/|["']{2}|\s|$).''', r'ios/build\.sh\b[^\n;&|]*\stest\b')
ALONE = ('bench.py', 'xctrace')
# They speak of simulators and of bench.py without starting them.
OURS = ('turno.py', 'turno.sh', 'test_turno.py', 'verify.py', 'swift_targets.py')


def expanded(word, given):
    return os.path.expanduser(re.sub(r'\$\{?(\w+)\}?', lambda each: given.get(each[1], each[0]), word))


def parts(command, folder=None):
    """The command and the text of each script it names, and of those they name: what it is going to do is written there."""
    folder, text, seen, pending, given = Path(folder or Path.cwd()), [], set(), [(' '.join(command), 0)], dict(os.environ)
    while pending:
        words, depth = pending.pop(); text.append(words)
        if depth > 4 or len(seen) > 60: continue
        # `U=/carpeta` in a script, then `zsh $U/otro.sh`.
        for name, value in re.findall(r'''(?:^|[;\s])(\w+)=["']?([^\s"';]+)''', words): given[name] = expanded(value, given)
        for word in set(re.findall(r'[\w./~$@{}+-]+\.(?:z?sh|py|bash)\b', words)) | (set(command) if depth == 0 else set()):
            try:
                path = Path(expanded(word, given))
                path = (path if path.is_absolute() else folder / path).resolve()
                # What every checkout has says of itself what it is: only these start a simulator or measure.
                if path in seen or path.name in OURS or not path.is_file() or path.stat().st_size > 200_000: continue
                seen.add(path); pending.append((path.read_text(errors='ignore'), depth + 1))
            except (OSError, ValueError): pass
    return text


def said(command, folder=None): return '\n'.join(parts(command, folder))


def needs(command):
    each = parts(command); text = '\n'.join(each)
    # Without its comments, which say how to use it, and with each order in one line.
    each = [re.sub(r'\\\n', ' ', re.sub(r'(?m)^\s*#.*$', '', part)) for part in each]
    # One script that has a simulator of its own written in it is enough to need the first: it would use it from under who has it.
    either = any(GIVEN in part for part in each) and not any(GIVEN not in part and re.search(rf'{SIMULATOR}|[0-9A-F]{{8}}-[0-9A-F-]{{27}}|\bbooted\b', part) for part in each)
    orders = '\n'.join(each) + f"\nDESTINO={os.environ.get('DESTINO', '')}"
    # Some flows, by name, and not all of them.
    few = re.search(r'-only-testing\b', orders) and not re.search(r'(?:recorridos|peliculas)\.(?:sh|py)', orders)
    phone = os.environ.get('TURNO_IPHONE') == '1' or any(re.search(sign, orders) for sign in PHONE)
    return {**({'short': True} if phone and (few or os.environ.get('TURNO_CORTO') == '1') else {}), **({'either': True} if phone and either else {}), 'phone': phone,
            'alone': os.environ.get('TURNO_SOLO') == '1' or any(sign in text for sign in ALONE)}


def read(*command, seconds=5): return subprocess.run(command, capture_output=True, text=True, timeout=seconds).stdout


def real(): return FOLDER == Path(tempfile.gettempdir())


def power():
    """(on battery, charge, lid closed), or None if it cannot be known now. On 23/12/2026 the Mac, closed and unplugged with turns running, went
    from 50 % to 28 % in 45 minutes and macOS put it to sleep for its heat."""
    try:
        said, lid = read('pmset', '-g', 'batt'), read('ioreg', '-r', '-k', 'AppleClamshellState', '-d', '1')
        if 'Power' not in said: return None
        charge = re.search(r'(\d+)%', said)
        return 'Battery Power' in said, int(charge[1]) if charge else 100, bool(re.search(r'"AppleClamshellState" = Yes', lid))
    except (OSError, subprocess.SubprocessError): return None


def carried():
    """Closed and on battery: it may be in a bag. Not known is not carried: what runs is only stopped for sure."""
    now = power()
    return bool(now and now[0] and now[2])


def unpowered(own, now, busy):
    """Why `own` cannot come in with this power, or None. `busy`: whether someone is already working."""
    if now is None: return 'no se sabe si el Mac está enchufado'
    battery, charge, closed = now
    if not battery: return None
    if closed: return 'el Mac está cerrado y con batería'
    if charge < CHARGE: return f'batería por debajo del {CHARGE} %'
    if own['phone']: return 'con batería no se arranca el simulador'
    return 'con batería, de uno en uno' if busy else None


def room(running=1):
    """Whether one more fits now beside those `running` without getting in anyone's way."""
    try:
        if 'Battery Power' in read('pmset', '-g', 'batt'): return False  # One at a time: `unpowered`.
        # The load average counts who waits, and a simulator is a crowd that does little: what is left of the processor, over a second.
        free, spare = int(read('sysctl', '-n', 'kern.memorystatus_level')), int(read('iostat', '-n', '0', '-c', '2', '-w', '1').split()[-4])
        alone = idle()
    except (OSError, TypeError, ValueError, IndexError, subprocess.SubprocessError): return False
    away, here = {1: (25, 10), 2: (28, 20), 3: (32, 25), 4: (36, 30)}, {1: (30, 20), 2: (35, 30), 3: (38, 40), 4: (42, 45)}
    memory, processor = (away if alone > 300 else here)[min(running, 4)]
    return free >= memory and spare >= processor


def idle(): return next((int(line.split()[-1]) / 1e9 for line in read('ioreg', '-c', 'IOHIDSystem', '-d', '4', '-r').splitlines() if 'HIDIdleTime' in line), 0)


@functools.lru_cache(None)
def there(): return f'    {SECOND} (' in read('xcrun', 'simctl', 'list', 'devices', 'available', seconds=30)


def second():
    """Whether the second simulator may go in now: it is there, the Mac is plugged in, with memory, and nobody is at it or it is on already. Only in the real queue."""
    if not real(): return False
    try:
        here = idle() < AWAY
        if int(read('sysctl', '-n', 'kern.memorystatus_level')) < (FREE_HERE if here else FREE) or 'Battery Power' in read('pmset', '-g', 'batt'): return False
        return bool(simulated(SECOND)) if here else there()
    except (OSError, ValueError, subprocess.SubprocessError): return False


def newborn(listing=None):
    """Whether a simulator, of whoever, is starting. Only for the real queue: the checks have a folder of their own."""
    if listing is None:
        if not real(): return False
        try: listing = read('ps', '-axo', 'etime=,ucomm=')
        except (OSError, subprocess.SubprocessError): return False
    for line in listing.splitlines():
        age, _, name = line.strip().partition(' ')
        if name.strip() != 'launchd_sim' or '-' in age: continue
        if sum(int(part) * 60 ** place for place, part in enumerate(reversed(age.split(':')))) < BORN: return True
    return False


def take(path):
    """That lock, or None if someone has it."""
    file = open(path, 'a')
    try: fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError: file.close(); return None
    return file


def empty(name):
    file = take(FOLDER / name)
    if file: file.close()
    return bool(file)


def queue(own=None):
    """What those who wait need, in order. Each keeps its ticket locked while it lives: one that can be locked is nobody's."""
    waiting = []
    for path in (FOLDER / 'deep-work-cola').glob('*.json'):
        if path == own: continue
        try:
            orphan = take(path)
            if orphan: path.unlink(missing_ok=True); orphan.close(); continue
            waiting.append(json.loads(path.read_text()))
        except (OSError, ValueError): pass
    return sorted(waiting, key=lambda ticket: ticket['since'])


def ahead(own, waiting, now=None):
    """Those of `waiting` that go before `own`. Whoever came first; but those of the simulator share their places out among themselves, the short
    first, and the long that has waited enough as one of them. One order for everybody: with pairs of rules three could wait in a circle."""
    now = now or time.time()
    line = sorted([own, *waiting], key=lambda each: each['since'])
    places = [place for place, each in enumerate(line) if each['phone'] and not each['alone']]
    fair = sorted((line[place] for place in places), key=lambda each: (not each.get('short') and now - each['since'] < OVERTAKEN, each['since']))
    for place, each in zip(places, fair): line[place] = each
    return line[:next(place for place, each in enumerate(line) if each is own)]


def turn(command, since, room=room, every=1.0):
    """Waits for its lane. Returns what it needs and the locks it holds; the lane is freed when they close, also if this process dies."""
    folder = FOLDER / 'deep-work-cola'
    folder.mkdir(exist_ok=True)
    path = folder / f'{os.getpid()}-{time.time_ns()}.json'
    # Seen by the others only once it is locked: before, it would pass for an orphan.
    draft = path.with_suffix('.new'); ticket = open(draft, 'a+'); fcntl.flock(ticket, fcntl.LOCK_EX); draft.rename(path)
    try:
        said_before = told = None
        while True:
            own = needs(command)  # Each time: its script may change while it waits.
            if own != said_before:
                ticket.seek(0); ticket.truncate(); ticket.write(json.dumps({'since': since, **own})); ticket.flush(); said_before = own
            # Nobody comes in while one is starting: what is running already has enough with it.
            if newborn(): time.sleep(every); continue
            waiting = queue(path); before = ahead({'since': since, **own}, waiting)
            if real():
                now = power()
                if why := unpowered(own, now, any(not empty(name) for name in LANES)):
                    if why != told: print(f'turno.sh: {why}; espero.', file=sys.stderr, flush=True); told = why
                    time.sleep(LOOK); continue
                # Those of the simulator wait for the plug: they hold nobody else meanwhile.
                if now[0]: before = [each for each in before if not each['phone']]
            held = grant({'since': since, **own}, before, room, every, narrow=any(each['phone'] and not each['alone'] and not each.get('either') for each in waiting))
            if held and needs(command) == own: return own, held
            for file in held or []: file.close()
            time.sleep(every)
    finally: path.unlink(missing_ok=True); ticket.close()


def grant(own, before, room, every=1.0, second=second, narrow=False):
    """The locks to go now, or None. The first lane is only for the simulator, and for who runs alone: with a long one of the Mac in it, four of the
    iPhone waited twenty minutes (24/12/2026). The others, for the first of those that can go in them.
    `narrow`: someone waits that can only use the first simulator; who can use either leaves it."""
    # One that runs alone and has just come lets the others by: closed from the first moment, the Mac stood empty while the last turn ended.
    if not own['alone']: before = [each for each in before if not each['alone'] or time.time() - each.get('since', 0) > PATIENCE]
    # The second has just come in and may be starting its own.
    if own['phone'] and not empty(SECOND_LOCK) and time.time() - (FOLDER / SECOND_LOCK).stat().st_mtime < SETTLE: return None
    leaves = narrow and own.get('either') and empty(SECOND_LOCK) and sum(empty(name) for name in LANES[1:]) >= len(LANES) - BESIDE_PHONE and second()
    # Who can only use the other lanes is not before one of the simulator.
    ahead = before if own['alone'] else [each for each in before if each['phone'] or each['alone']]
    if (own['phone'] or own['alone']) and not ahead and not leaves and (first := take(FOLDER / LANES[0])):
        held = [first]
        for name in LANES[1:] if own['alone'] else ():
            if not (more := take(FOLDER / name)):
                for file in held: file.close()
                return None
            held.append(more)
        # Said in the lock itself, for those who look at how many more fit.
        first.truncate(0); first.write('simulador' if own['phone'] else ''); first.flush()
        # More may be there already, let in beside another: it waits here, with its lane taken so that nobody else comes in, until one ends.
        while own['phone'] and not own['alone'] and sum(not empty(name) for name in LANES[1:]) > BESIDE_PHONE: time.sleep(every)
        os.utime(first.fileno())
        return held
    if own['alone'] or own['phone'] and not own.get('either'): return None
    # One that runs alone closes the other lanes only once it is the next: behind others, it would leave them empty all that time.
    if any(place == 0 for place, each in enumerate(before) if each['alone']): return None
    # Those of the same kind that came before, and who waits for the second simulator if now it can go in.
    if own['phone']:
        if any(each.get('either') for each in before) or not empty(SECOND_LOCK) or not second(): return None
    elif any(not each['phone'] for each in before if not each['alone']) or (any(each.get('either') for each in before) and empty(SECOND_LOCK) and second()): return None
    # How many run says how much has to be left, not which lane is free: the second may empty before the third.
    running, free = [], None
    for name in LANES:
        file = take(FOLDER / name)
        if not file: running.append(name)
        elif free or name == LANES[0]: file.close()
        else: free = file
    if not free: return None
    phones = (LANES[0] in running and (FOLDER / LANES[0]).read_text(errors='ignore') == 'simulador') or own['phone'] or not empty(SECOND_LOCK)
    if len(running) > BESIDE_PHONE and phones: free.close(); return None
    entered = max((os.stat(FOLDER / name).st_mtime for name in running), default=0)
    if own['phone']:
        # Never two being born at once: `newborn` does not see yet the one that has just come in.
        if time.time() - entered < SETTLE or not (twin := take(FOLDER / SECOND_LOCK)): free.close(); return None
        os.utime(free.fileno()); os.utime(twin.fileno())
        return [free, twin]
    # With the Mac empty it always goes in; and one of the Mac beside the simulator, if it has waited enough and there is no other: they never stop.
    waited = time.time() - own.get('since', time.time()) > OVERTAKEN
    if not running or (running == [LANES[0]] and waited) or ((len(running) < 2 or time.time() - entered >= SETTLE) and room(len(running))):
        os.utime(free.fileno())
        return [free]
    free.close(); return None


def quiet_phone(name=SIMULATOR):
    """Leaves the simulator on for the next one, and someone to turn it off if nobody comes. With a folder of its own (the checks) this queue is
    not the real one: it does not know who is using it."""
    if not real(): return
    try:
        # Who waits may never get the second, if Ángel comes back: that one always has who turns it off.
        if (name == SIMULATOR and any(ticket['phone'] for ticket in queue())) or not read('pgrep', '-x', 'launchd_sim'): return
        if int(read('sysctl', '-n', 'kern.memorystatus_level')) < 30: read('xcrun', 'simctl', 'shutdown', name, seconds=30)
        else: subprocess.Popen([sys.executable, __file__, '--apagar', str(WARM), name], start_new_session=True, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, ValueError, subprocess.SubprocessError): pass


def cool(seconds, name=SIMULATOR):
    """Turns the simulator off after so many seconds, unless another turn of it has begun or waits: that one will see to it. At once if the Mac
    is closed on battery, whoever waits. By the clock on the wall: the other one stops while the Mac sleeps, and it stayed on for hours."""
    begun, lock = time.time(), FOLDER / (LANES[0] if name == SIMULATOR else SECOND_LOCK)
    while not (away := carried()) and time.time() - begun < seconds: time.sleep(min(LOOK, max(0, seconds - time.time() + begun)))
    try:
        if name == SIMULATOR and not away and any(ticket['phone'] for ticket in queue()): return
        if lock.stat().st_mtime > begun and (name == SECOND or lock.read_text(errors='ignore') == 'simulador'): return
        read('xcrun', 'simctl', 'shutdown', name, seconds=30)
    except (OSError, subprocess.SubprocessError): pass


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
    # One that is frozen does not hear that it has to end until it goes on.
    for each in (how, signal.SIGCONT) if how == signal.SIGTERM else (how,):
        for pid in pids:
            try: os.kill(pid, each)
            except (ProcessLookupError, PermissionError): pass


def simulated(own=SIMULATOR, devices=Path.home() / 'Library/Developer/CoreSimulator/Devices'):
    """The processes of that simulator of the queue: they hang from launchd, not from the turn, and go on by themselves."""
    for line in subprocess.check_output(['ps', '-axo', 'pid=,command='], text=True, errors='replace').splitlines():
        pid, _, command = line.strip().partition(' ')
        if not command.startswith('launchd_sim ') or not (udid := re.search(r'/Devices/([0-9A-F-]{36})/', command)): continue
        try: name = plistlib.loads((devices / udid[1] / 'device.plist').read_bytes()).get('name')
        except (OSError, ValueError, plistlib.InvalidFileException): continue
        if name == own: return family(int(pid))
    return []


def freeze(everyone, frozen):
    """Stops all that `everyone()` says and is not in `frozen` yet, and what they started meanwhile; there it leaves them, also if it fails halfway.
    Whoever starts others first: it does not see them stop."""
    for _ in range(20):
        new = [pid for pid in everyone() if pid not in frozen]
        if not new: break
        frozen += new; stop(new, signal.SIGSTOP)


def kind(commands):
    return next((kind for kind, signs in KINDS if any(re.search(sign, command) for command in commands for sign in signs)), 'otro')


def doing(root):
    lines = {}
    for line in subprocess.check_output(['ps', '-axo', 'pid=,command='], text=True, errors='replace').splitlines():
        pid, _, command = line.strip().partition(' ')
        lines[int(pid)] = command + ' '
    return kind([lines.get(pid, '') for pid in family(root)])


def still(process, halt, others, look):
    """Everything of the turn stays as it is until `halt` says no, or someone ends it. Whatever happens, nothing is left frozen."""
    frozen = []
    try:
        while process.poll() is None:
            if not frozen: print('turno.sh: el Mac está cerrado y con batería; el trabajo se queda parado hasta que se enchufe o se abra.', file=sys.stderr, flush=True)
            # Again each time: a simulator that was starting is born from launchd, after the rest has stopped.
            try: freeze(lambda: family(process.pid) + others(), frozen)
            except (OSError, ValueError, subprocess.SubprocessError): pass
            time.sleep(look)
            if not halt(): break
    finally: stop(reversed(frozen), signal.SIGCONT)


def run(command, seconds, grace=10, spent=None, every=2, forbidden=None, halt=None, others=list, look=5):
    """`spent`: a counter that gets the seconds of each kind of work, looked at `every` so many. `forbidden`: a kind that ends it. `halt`: says,
    asked every `look` seconds, when all of it has to stay still, with what `others` says; that time does not count, nor the one the Mac sleeps."""
    process, end, before, looked = subprocess.Popen(command), time.monotonic() + seconds, None, 0
    while (left := end - time.monotonic()) > 0:
        begun = time.monotonic()
        if halt and begun - looked >= look:
            looked = begun
            if halt():
                still(process, halt, others, look)
                end += time.monotonic() - begun
                if spent is not None: spent['parado'] += time.monotonic() - begun
                # It had ended before it could be frozen: asked again, it would be frozen and let go for as long as the lid is closed.
                if process.poll() is not None: return process.returncode
                continue
        try: return process.wait(min(left, every))
        except subprocess.TimeoutExpired: pass
        if spent is None: continue
        try:
            now = doing(process.pid); spent[now] += time.monotonic() - begun
            # Twice: `xcrun` calls xcodebuild for a moment to ask it where the SDK is.
            if now == forbidden == before: why = 'usa el simulador sin decirlo: lánzalo con TURNO_IPHONE=1'; break
            before = now
        except (OSError, subprocess.SubprocessError, ValueError): pass  # Only the account is lost.
    else: why = f'más de {seconds / 60:.0f} minutos'
    print(f'turno.sh: {why}; se para y se suelta el turno: {" ".join(command)}', file=sys.stderr, flush=True)
    pids = family(process.pid)
    stop(pids, signal.SIGTERM)
    try: process.wait(grace)
    except subprocess.TimeoutExpired: pass
    stop(pids, signal.SIGKILL)
    process.wait()
    return 124


class Watch:
    """How much of this Mac was left while a turn worked, every few seconds: without it nobody knows whether a failure was the load."""
    def __init__(self, seconds=10):
        self.memory, self.seconds = [], seconds
        try: self.process = subprocess.Popen(['iostat', '-n', '0', '-w', str(seconds)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        except OSError: self.process = None
        threading.Thread(target=self.look, daemon=True).start()

    def look(self):
        while self.memory is not None:
            try: self.memory.append(int(read('sysctl', '-n', 'kern.memorystatus_level')))
            except (AttributeError, OSError, ValueError, subprocess.SubprocessError): pass
            time.sleep(self.seconds)

    def end(self):
        memory, self.memory, idle = self.memory, None, []
        if self.process:
            self.process.terminate()
            rows = [line.split() for line in self.process.communicate()[0].splitlines()]
            idle = [int(row[2]) for row in rows if len(row) == 6 and row[2].isdigit()][1:]  # The first is since the Mac started.
        return {**({'memoria': min(memory)} if memory else {}), **({'procesador': [round(statistics.mean(idle)), min(idle)]} if idle else {})}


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
    if arguments[0] == '--apagar': cool(float(arguments[1]), *arguments[2:3]); return 0
    command, begun, spent = arguments[1:], time.time(), collections.Counter()
    try: queued = float(os.environ.pop('TURNO_DESDE').replace(',', '.'))
    except (KeyError, ValueError): queued = begun
    own, held = turn(command, queued)
    for mark in ('TURNO_SOLO', 'TURNO_IPHONE', 'TURNO_CORTO'): os.environ.pop(mark, None)  # Of this turn, not of what it runs: another inside would inherit it.
    lane = 'todos' if own['alone'] else str(1 + next(n for n, name in enumerate(LANES) if held[0].name.endswith('/' + name)))
    beside = lane not in ('1', 'todos')
    simulator = SECOND if own['phone'] and beside else SIMULATOR
    if own['phone']: os.environ[GIVEN] = simulator
    begun, clock = time.time(), time.monotonic()
    def leave(number, _):
        # Stopped from outside: nothing it started goes on without a turn.
        rest = [pid for pid in family(os.getpid()) if pid != os.getpid()]
        stop(rest, signal.SIGTERM); time.sleep(1); stop(rest, signal.SIGKILL); sys.exit(128 + number)
    for number in (signal.SIGTERM, signal.SIGHUP): signal.signal(number, leave)
    # Two at once make each slower: only what runs alone is judged by the clock.
    if own['alone']: os.environ.pop('DEEPWORK_TIMES', None)
    else: os.environ['DEEPWORK_TIMES'] = 'off'
    # The simulator and who is at the Mac go before what works beside them, also for the disk.
    os.nice(15 if beside else 10)
    command = ['/usr/sbin/taskpolicy', '-d', 'utility', *command] if beside else command
    watch = Watch()
    # Left frozen by a turn that was killed at once: this one would wait for a simulator that does not answer.
    if own['phone'] and real(): stop(reversed(simulated(simulator)), signal.SIGCONT)
    try: code = run(command, float(arguments[0]), spent=spent, forbidden='simulador' if beside and not own['phone'] else None, halt=carried if real() else None,
                    others=(lambda: simulated(simulator)) if own['phone'] else list)
    finally:
        if not beside or own['phone']: quiet_phone(simulator)
        for file in held: file.close()
    code = code if code >= 0 else 128 - code  # Ended by a signal: as a shell says it.
    used = resource.getrusage(resource.RUSAGE_CHILDREN)
    ended = time.time()
    note({'fin': round(ended), 'espera': round(begun - queued, 1), 'trabajo': round(time.monotonic() - clock - spent['parado'], 1), 'cpu': round(used.ru_utime + used.ru_stime, 1),
          'en': {kind: round(value, 1) for kind, value in spent.items()}, 'codigo': code, 'carril': lane, **({'simulador': simulator} if own['phone'] else {}), 'libre': watch.end(), 'carpeta': Path.cwd().name, 'orden': ' '.join(arguments[1:])[:300]})
    return code


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
