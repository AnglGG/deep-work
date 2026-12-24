"""The iPhone's flows (`ios/UITests`), only when something they use has changed since they last passed.

  zsh ios/recorridos.sh               pass them, or say when they passed with this same content
  zsh ios/recorridos.sh --otra-vez    pass them anyway

What passed is remembered for every checkout of this Mac in `~/Library/Caches/deep-work-recorridos`: only whole runs without a failure, of
content that did not change meanwhile.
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
SIMULATOR = 'Turno 17e'  # The one of the queue (`turno.py`).
APP = 'local.angel.deepwork.ios'
# The first opens a real page of the web in Safari; the second is for `ios/upgrade.sh`, over an older app, and here would only be left out.
SKIPPED = ['FlowTests/testShareAPage', 'FlowTests/testOpensOverTheOlderApp', 'FilmTests']  # The films, `ios/peliculas.sh`.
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
    found = [(system, device['udid']) for system, own in sorted(devices.items()) for device in own if device['name'] == SIMULATOR]
    if not found: raise SystemExit(f'No hay un simulador «{SIMULATOR}».')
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
    commit = subprocess.run(['git', 'rev-parse', '--short', 'HEAD'], cwd=project, capture_output=True, text=True).stdout.strip()
    folder.mkdir(parents=True, exist_ok=True)
    draft = folder / f'.{key}.{os.getpid()}'
    draft.write_text(json.dumps({'cuantos': count, 'cuando': time.strftime('%d/%m a las %H:%M'), 'commit': commit}))
    draft.rename(folder / key)
    return True


def clean(udid, run=subprocess.run):
    """The app as never installed: iOS remembers that it may give notices, and then the flow that says no is left out. The simulator stays on."""
    # Deleting it is not enough, and both need it on: `-b` starts it only if it is off.
    for step in (['bootstatus', udid, '-b'], ['uninstall', udid, APP], ['privacy', udid, 'reset', 'all', APP]):
        done = run(['xcrun', 'simctl', *step], capture_output=True, text=True)
        if done.returncode: print(f'Recorridos: no se pudo empezar limpio (simctl {step[0]}): {done.stderr.strip()}'); return False
    return True


def flows(udid):
    """Compiles and passes them. How many passed, or 0 if any did not."""
    if not clean(udid): return 0
    build, result = ['zsh', 'ios/build.sh', '-quiet'], 'build/ui.xcresult'
    subprocess.run(['rm', '-rf', result], cwd=PROJECT, check=True)
    code = subprocess.run([*build, '-resultBundlePath', result, *('-skip-testing:DeepWorkUITests/' + name for name in SKIPPED), 'test'], cwd=PROJECT,
                          env={**os.environ, 'DESTINO': f'platform=iOS Simulator,id={udid}'}).returncode
    read = subprocess.run(['xcrun', 'xcresulttool', 'get', 'test-results', 'summary', '--path', result], cwd=PROJECT, capture_output=True, text=True)
    if read.returncode: print(f'Recorridos: FALLO, no hay informe (código {code}).'); return 0
    summary = json.loads(read.stdout)
    for failure in summary.get('testFailures', []): print(f'✗ {failure.get("testName")}: {failure.get("failureText")}')
    total, passed = summary['totalTestCount'], summary['passedTests']
    print(f'Recorridos: {passed} de {total} bien en {summary["finishTime"] - summary["startTime"]:.0f} s. Fotos y detalle: {result}')
    return passed if code == 0 and total and passed == total else 0


def main(arguments):
    if set(arguments) - {'--otra-vez', '--con-turno'}: raise SystemExit(__doc__)
    again, inside = '--otra-vez' in arguments, '--con-turno' in arguments
    used, udid = tools()
    def turn():
        # Looked at again inside: another checkout may have passed the same while this one waited.
        ios = str(PROJECT / 'ios/recorridos.sh')
        code = subprocess.run(['zsh', 'scripts/turno.sh', 'zsh', ios, '--con-turno', *(['--otra-vez'] if again else [])], cwd=PROJECT, env={**os.environ, 'TURNO_IPHONE': '1'}).returncode
        sys.exit(code)
    return 0 if once(PROJECT, used, (lambda: flows(udid)) if inside else turn, again=again) else 1


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
