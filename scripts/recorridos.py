"""The iPhone's flows (`ios/UITests`), only when something they use has changed since they last passed.

  zsh ios/recorridos.sh               pass them, or say when they passed with this same content
  zsh ios/recorridos.sh --otra-vez    pass them anyway

What passed is remembered for every checkout of this Mac in `~/Library/Caches/deep-work-recorridos`, only of content that did not change
meanwhile: after a run with a failure, the next one of that same content passes only what was left.
What fails is passed once more in the same turn. If then it passes the run is good, but it is said and noted in
`~/Library/Logs/deep-work-recorridos.jsonl`: it may be a real fault that shows now and then.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

PROJECT = Path(__file__).resolve().parents[1]
PASSED = Path.home() / 'Library/Caches/deep-work-recorridos'
SIMULATOR = 'Turno 17e'  # The one of the queue (`turno.py`), which has another the same and says which it gives: what passed in one, passed.
GIVEN = os.environ.get('TURNO_SIMULADOR') or SIMULATOR
APP = 'local.angel.deepwork.ios'
# The first opens a real page of the web in Safari; the second is for `ios/upgrade.sh`, over an older app, and here would only be left out.
SKIPPED = ['FlowTests/testShareAPage', 'FlowTests/testOpensOverTheOlderApp', 'FilmTests']  # The films, `ios/peliculas.sh`.
SECOND = Path.home() / 'Library/Logs/deep-work-recorridos.jsonl'
FEW = 3  # So many failures at most are passed again: more are no bad luck.
NOT_USED = ('ios/README.md', 'ios/device.sh')


def sources(project):
    """Every file of `ios/` as it is now, committed or not, and what its links bring from `native-swift`."""
    listed = subprocess.check_output(['git', 'ls-files', '-coz', '--exclude-standard', 'ios', 'scripts/recorridos.py'], cwd=project, text=True)
    for name in sorted(set(filter(None, listed.split('\0')))):
        path = project / name
        if name in NOT_USED or not path.exists(): continue  # Deleted, and not committed yet.
        if path.is_symlink() and path.is_dir():
            root = path.resolve()
            # As `ios/Core/Package.swift` takes them.
            yield from ((f'{name}/{file.relative_to(root)}', file) for file in sorted(root.rglob('*'))
                        if file.is_file() and file.name not in ('module.json', '.DS_Store') and file.relative_to(root).parts[0] != 'tests')
        else: yield name, path


def fingerprint(project, tools):
    value = hashlib.sha256(json.dumps([tools, SIMULATOR, SKIPPED]).encode())
    for name, path in sources(project): value.update(f'{name}\0{hashlib.sha256(path.read_bytes()).hexdigest()}\0'.encode())
    return value.hexdigest()


def tools():
    """The compiler and the simulator's system: another one may draw or answer differently."""
    devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j'], text=True))['devices']
    found = [(system, device['udid']) for system, own in sorted(devices.items()) for device in own if device['name'] == GIVEN]
    if not found: raise SystemExit(f'No hay un simulador «{GIVEN}».')
    return [subprocess.check_output(['xcodebuild', '-version'], text=True), found[-1][0]], found[-1][1]


def known(key, folder):
    try: return json.loads((folder / key).read_text())
    except (OSError, ValueError): return None


def once(project, tools, work, folder=PASSED, again=False, what='Recorridos'):
    """`work` passes the flows and says whether all did. Not called if this content already passed."""
    key = fingerprint(project, tools)
    if not again and (last := known(key, folder)):
        print(f'{what}: ya pasaron {last["cuantos"]} con este mismo contenido, el {last["cuando"]}, en {last["commit"]}. No se repiten.')
        return True
    count = work()
    if not count: return False
    if fingerprint(project, tools) != key:
        print('Pasaron, pero algo cambió mientras tanto: no cuenta para la próxima.')
        return True
    folder.mkdir(parents=True, exist_ok=True)
    draft = folder / f'.{key}.{os.getpid()}'
    draft.write_text(json.dumps({'cuantos': count, 'cuando': time.strftime('%d/%m a las %H:%M'), 'commit': commit(project)}))
    draft.rename(folder / key)
    return True


def clean(udid, run=subprocess.run):
    """The app as never installed: iOS remembers that it may give notices, and then the flow that says no is left out. The simulator stays on."""
    # Deleting it is not enough, and both need it on: `-b` starts it only if it is off.
    for step in (['bootstatus', udid, '-b'], ['uninstall', udid, APP], ['privacy', udid, 'reset', 'all', APP]):
        done = run(['xcrun', 'simctl', *step], capture_output=True, text=True)
        if done.returncode: print(f'Recorridos: no se pudo empezar limpio (simctl {step[0]}): {done.stderr.strip()}'); return False
    return True


def outcome(path, run=subprocess.run):
    """({flow: whether it passed}, {flow: why not}, seconds) of a report, or None without one."""
    reports = []
    for part in ('summary', 'tests'):
        read = run(['xcrun', 'xcresulttool', 'get', 'test-results', part, '--path', path], cwd=PROJECT, capture_output=True, text=True)
        if read.returncode: return None
        reports.append(json.loads(read.stdout))
    summary, passed, pending = reports[0], {}, list(reports[1]['testNodes'])
    for node in pending:
        if node.get('nodeType') == 'Test Case': passed[node['nodeIdentifier'].removesuffix('()')] = node.get('result') == 'Passed'
        else: pending += node.get('children', [])
    why = {each['testIdentifierString'].removesuffix('()'): each.get('failureText', '') for each in summary.get('testFailures', [])}
    return passed, why, summary['finishTime'] - summary['startTime']


def attempt(udid, result, step, chosen):
    """Passes `chosen` (arguments of xcodebuild) from a clean app and reads what came out."""
    if not clean(udid): return None
    subprocess.run(['rm', '-rf', result], cwd=PROJECT, check=True)
    code = subprocess.run(['zsh', 'ios/build.sh', '-quiet', '-resultBundlePath', result, *chosen, step], cwd=PROJECT,
                          env={**os.environ, 'DESTINO': f'platform=iOS Simulator,id={udid}'}).returncode
    found = outcome(result)
    if not found or not found[0]: print(f'Recorridos: FALLO, no hay informe (código {code}).'); return None
    if code and all(found[0].values()): print(f'Recorridos: FALLO, xcodebuild acabó con el código {code}.'); return None
    return found


def commit(project=PROJECT):
    return subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=project, capture_output=True, text=True).stdout.strip()


def second(flow, why, log=SECOND, now=None):
    """Notes a flow that failed and then passed, and says it: louder if it is not the first time in a day."""
    now = now or time.time()
    try: before = [json.loads(line) for line in log.read_text().splitlines()]
    except (OSError, ValueError): before = []
    today = [each for each in before if each['recorrido'] == flow and each['cuando'] > now - 86400]
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open('a') as file:
        file.write(json.dumps({'cuando': round(now), 'recorrido': flow, 'commit': commit(), 'carga': round(os.getloadavg()[0]), 'motivo': why}, ensure_ascii=False) + '\n')
    print(f'⚠︎ {flow}: falló y luego pasó, sin cambiar nada. {why}')
    if today: print(f'‼︎ {flow.upper()} HA FALLADO A LA PRIMERA {len(today) + 1} VECES EN 24 HORAS: no es mala suerte, hay que mirarlo ({log}).')


def flows(udid, part=None, attempt=attempt, second=second):
    """Compiles and passes them, without those that `part` says that already passed. How many passed, or 0 if any did not."""
    last = (part and known(part.name, part.parent)) or {'bien': [], 'mal': {}}
    done = set(last['bien'])
    if done: print(f'Recorridos: {len(done)} ya pasaron con este mismo contenido; solo los que faltan.')
    found = attempt(udid, 'build/ui.xcresult', 'test', ['-skip-testing:DeepWorkUITests/' + name for name in [*SKIPPED, *sorted(done)]])
    if not found: return 0
    passed, why, seconds = found
    for flow, reason in why.items(): print(f'✗ {flow}: {reason}')
    print(f'Recorridos: {sum(passed.values())} de {len(passed)} bien en {seconds:.0f} s. Fotos y detalle: build/ui.xcresult')
    # Of this same content it failed before: that it passes now is as much luck as at the second go.
    for flow, reason in last['mal'].items():
        if passed.get(flow): second(flow, reason)
    left = sorted(flow for flow, good in passed.items() if not good)
    if 0 < len(left) <= FEW:
        print(f'Se repite una vez: {", ".join(left)}.', flush=True)
        if again := attempt(udid, 'build/ui-segunda.xcresult', 'test-without-building', ['-only-testing:DeepWorkUITests/' + flow for flow in left]):
            for flow, reason in again[1].items(): print(f'✗ {flow}, otra vez: {reason}')
            for flow in [flow for flow in left if again[0].get(flow)]: passed[flow] = True; second(flow, why.get(flow, 'se saltó'))
    done |= {flow for flow, good in passed.items() if good}
    if all(passed.values()): return len(done)
    if part and done:
        part.parent.mkdir(parents=True, exist_ok=True)
        draft = part.with_name(f'.{part.name}.{os.getpid()}'); draft.write_text(json.dumps({'bien': sorted(done), 'mal': {flow: why.get(flow, 'se saltó') for flow, good in passed.items() if not good}}, ensure_ascii=False)); draft.rename(part)
    return 0


def main(arguments):
    if set(arguments) - {'--otra-vez', '--con-turno'}: raise SystemExit(__doc__)
    again, inside = '--otra-vez' in arguments, '--con-turno' in arguments
    used, udid = tools()
    key = fingerprint(PROJECT, used); part = None if again else PASSED / (key + '.parte')
    def work():
        count = flows(udid, part)
        # What passed was of another content.
        if part and fingerprint(PROJECT, used) != key: part.unlink(missing_ok=True)
        return count
    def turn():
        # Looked at again inside: another checkout may have passed the same while this one waited.
        ios = str(PROJECT / 'ios/recorridos.sh')
        code = subprocess.run(['zsh', 'scripts/turno.sh', 'zsh', ios, '--con-turno', *(['--otra-vez'] if again else [])], cwd=PROJECT,
                              env={**os.environ, 'TURNO_IPHONE': '1', **({'TURNO_CORTO': '1'} if part and part.exists() else {})}).returncode
        sys.exit(code)
    return 0 if once(PROJECT, used, work if inside else turn, again=again) else 1


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
