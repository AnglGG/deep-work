"""Checks: the groups you name, the ones your change can break, or all of them.

  zsh scripts/check.sh                  affected by the uncommitted changes (with none: by this branch since `main`)
  zsh scripts/check.sh --base REF       affected by everything since REF
  zsh scripts/check.sh --all            every group and the packaged app
  zsh scripts/verify.sh GROUP…          those groups; --list names them

A group's reports and PNGs stay in `build/checks/<group>/` until its next run.
A group that already passed today with this same program, in this checkout or another, says so and is not passed again: `--otra-vez` passes it, and
so does naming it.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import signal
import subprocess
import sys
import threading
import time

from swift_targets import build_harness, build_modules, compiler, digest, load, ordered

PROJECT = Path(__file__).resolve().parents[1]
CHECKS = PROJECT / 'build/checks'
UNIT = ['scripts/tests', *sorted(str(p.relative_to(PROJECT)) for p in PROJECT.glob('integrations/*/tests'))]
LONGEST = ['swift-desktop', 'swift-calendar-adapter', 'swift-sync-domain', 'app', 'swift-planner-ui']  # They start first, so none is left alone at the end.
ROOMY = (os.cpu_count() or 1) >= 8  # GitHub's machines have three processors: there, fewer things at once.
JOBS = 5 if ROOMY else 3  # Groups at once: most of their time is waiting.
PASSED = Path.home() / 'Library/Caches/deep-work-pruebas'
TOOLS = {'scripts/swift_targets.py', 'scripts/verify.py', 'scripts/sin_ventanas.m', 'scripts/avance.swift'}


def suites(modules):
    return {group: (name, test) for name, module in modules.items() for group, test in module['suites'].items()}


def all_groups(modules):
    return ['unit', *suites(modules), 'app']


def affected(paths, modules, project=PROJECT):
    """Groups that can break when `paths` change: a check file, its suite; a source, its module's and its users'."""
    groups = suites(modules)
    selected = {'unit'} if paths else set()  # It reads every file: the example data must be invented.
    for path in paths:
        full = project / path
        owner = next((name for name, module in modules.items() if full.is_relative_to(module['path'])), None)
        if path in TOOLS: return all_groups(modules)
        if owner and path.endswith('.md'): continue
        if owner and 'tests' in full.relative_to(modules[owner]['path']).parts:
            own = [g for g, (name, test) in groups.items() if name == owner and full.is_relative_to(project / test['harness'])]
            selected.add(max(own, key=lambda g: len(groups[g][1]['harness'])))
        elif owner:
            selected.update(g for g, (name, test) in groups.items()
                            if owner in ordered(modules, [name, *test.get('dependencies', [])]))
        elif path.startswith('native-swift/'): return all_groups(modules)  # A removed module.
        elif path.startswith('native-entry/'): selected.add('app')
        elif path.startswith('scripts/') and not path.startswith('scripts/tests/'): selected.add('app')
    return [group for group in all_groups(modules) if group in selected]


def changed_paths(base=None):
    def git(*args): return subprocess.check_output(['git', *args], cwd=PROJECT, text=True).split('\0')
    pending = git('diff', '--name-only', '--no-renames', '-z', 'HEAD') + git('ls-files', '-o', '--exclude-standard', '-z')
    if base is None and not any(pending): base = 'main'
    if base: pending += git('diff', '--name-only', '--no-renames', '-z', base + '...HEAD')
    return sorted(filter(None, set(pending)))


def run_unit(folder, log):
    count = 0
    for tests in UNIT:
        # An integration's checks import its package from the folder above them.
        top = tests if tests.startswith('scripts/') else str(Path(tests).parent)
        # In a session of its own: those of the queue stop processes, and when a group with one stopped is orphaned macOS ends all of it. On GitHub that
        # group is also the one of the program that runs the job, which died without a word (actions/runner-images#14833).
        result = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', tests, '-t', top], cwd=PROJECT, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120, start_new_session=True)
        log.write(result.stdout)
        if result.returncode: raise RuntimeError(result.stdout[-3000:])
        count += int(result.stdout.rsplit('Ran ', 1)[1].split()[0])
    return count


def run_app(folder, log):
    """The product as it ships, optimised and signed ad hoc; the copy goes once its signature verifies."""
    from native_app_build import package
    package(PROJECT, folder / 'Deep Work.app', '-', log)
    shutil.rmtree(folder / 'Deep Work.app')
    return 1


def run_together(binary, folder, processes, timeout=900):
    """The parts of a suite shared among several processes of it (`inTurns`), once all have ended: the first code that is not 0, the parts
    begun and not finished, and how many checks the finished ones made."""
    turns = folder / 'turnos'
    turns.mkdir()
    logs = [folder / ('log.txt' if part == 0 else f'log-{part + 1}.txt') for part in range(processes)]
    running, end = [], time.monotonic() + timeout
    try:
        for part, path in enumerate(logs):
            extra = {'CHECKS_TURNS': str(turns), **({'CHECKS_PART': str(part + 1)} if part else {})}
            with path.open('a') as log:
                running.append(subprocess.Popen([str(binary), str(folder)], cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, env={**os.environ, **extra}))
        codes = [process.wait(max(1, end - time.monotonic())) for process in running]
    finally:
        for process in running:
            if process.poll() is None: process.kill()
            process.wait()
    with logs[0].open('a') as log:
        for path in logs[1:]: log.write(path.read_text(errors='replace')); path.unlink()
    names = (turns / 'partes').read_text().split('\n') if (turns / 'partes').is_file() else []
    done = {int(path.stem): int(path.read_text()) for path in turns.glob('*.hecha')}
    begun = {int(path.name) for path in turns.iterdir() if path.name.isdigit()}
    code = next((code for code in codes if code), 0)
    if not code and (not names or len(done) != len(names)):
        raise RuntimeError(f'se hicieron {len(done)} partes de {len(names) or "?"}; faltan: ' + ', '.join(name for n, name in enumerate(names) if n not in done))
    shutil.rmtree(turns)
    return code, [names[n] for n in sorted(begun - set(done))], sum(done.values())


def run_suite(binary, folder, log, processes=1):
    log.flush()
    if processes > 1: code, parts, made = run_together(binary, folder, processes)
    else: code, parts, made = subprocess.run([str(binary), str(folder)], cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, timeout=900).returncode, [], None
    def wrong(why, parts=parts):
        alone = f'\n  Solo {"esa parte" if len(parts) == 1 else "una de ellas"}: CHECKS_ONLY={parts[0]} zsh scripts/verify.sh {folder.name}' if parts else ''
        return RuntimeError((f'[{", ".join(parts)}] ' if parts else '') + why + alone)
    # `scripts/sin_ventanas.m`: the screen is of whoever is using this Mac, and nothing stays waiting.
    # With CHECKS_KEEP_GOING it only writes it down and goes on: it is a failure all the same.
    tried = next((line for line in (folder / 'log.txt').read_text(errors='replace').splitlines() if line.startswith('✗ la prueba intentó')), None)
    if tried or code == 97: raise wrong(tried or 'intentó abrir algo en la pantalla')
    if code == -signal.SIGALRM: raise wrong('pasó un rato sin avanzar ninguna comprobación y se cerró sola')
    count, reported, failed, errors = 0, 0, [], []
    for path in sorted(folder.rglob('native-*.json')):
        report = json.loads(path.read_text())
        failed += [check for check in report['checks'] if check['passed'] is not True]
        if report['passed'] is not True: errors.append(report.get('error') or 'informe fallido')
        if report['verification']['becameActive'] is not False or report['windowCountVisible'] != 0:
            raise wrong('la prueba mostró una ventana o activó la app')
        count += len(report['checks'])
        if path.parent == folder and path.name.startswith('native-module'): reported += len(report['checks'])
    if failed: raise wrong('; '.join(check['name'] for check in failed), sorted({check['part'] for check in failed if check.get('part')}))
    if errors: raise wrong('; '.join(errors))
    if code: raise wrong(f'terminó con {code}; mira {folder / "log.txt"}')
    if not (folder / 'native-module.json').is_file(): raise RuntimeError('sin informe')
    if made is not None and made != reported: raise RuntimeError(f'las partes hicieron {made} comprobaciones y los informes traen {reported}')
    return count


def program(binary, name, test, modules, project=PROJECT):
    """What a suite passes with: its executable, the libraries it loads, and the files that it may read of its modules. Also the day, because many look
    at the clock, and whether times are judged."""
    value = hashlib.sha256(json.dumps([time.strftime('%F'), os.environ.get('DEEPWORK_TIMES'), platform.mac_ver()[0], compiler(), test], sort_keys=True).encode())
    needed = ordered(modules, [name, *test.get('dependencies', [])])
    own = {path for each in {name, *test.get('dependencies', [])} for path in modules[each]['path'].rglob('*') if path.is_file() and path.name != '.DS_Store'}
    tools = [project / 'scripts/verify.py', project / 'scripts/deep-work-history.py']  # The second, for the mailbox of the desktop.
    for path in [binary, *(project / f'build/debug/lib{each}.dylib' for each in needed), *sorted(own), *tools]: value.update(f'{path.relative_to(project)}\0{digest(path)}\0'.encode())
    return value.hexdigest()


def asked_apart(environment):
    """Whether something changes what a suite does or leaves. Going on after a failure does not: what passes, passes the same."""
    # With the times judged it is a measure, and a measure is made.
    return environment.get('DEEPWORK_TIMES') != 'off' or any(name.startswith(('CHECKS_', 'SYNC_')) and name != 'CHECKS_KEEP_GOING' for name in environment)


def remembered(key, folder=None):
    try: return json.loads(((folder or PASSED) / key).read_text())
    except (OSError, ValueError): return None


def remember(key, folder=None, **what):
    folder = folder or PASSED; folder.mkdir(parents=True, exist_ok=True)
    for old in folder.iterdir():
        try:
            if time.time() - old.stat().st_mtime > 86400: old.unlink()
        except OSError: pass  # Another checkout has just done it.
    draft = folder / f'.{key}.{os.getpid()}'
    draft.write_text(json.dumps({'hora': time.strftime('%H:%M'), **what}, ensure_ascii=False)); draft.rename(folder / key)


def alone(only, groups, modules):
    """Why `CHECKS_ONLY` cannot be used here, if it cannot: left in the environment, a normal run would be green with one part."""
    if not only: return None
    shared = [group for group, (name, test) in suites(modules).items() if test.get('processes', 1) > 1]
    if len(groups) == 1 and groups[0] in shared: return None
    return f'CHECKS_ONLY={only} está puesto y dejaría partes sin pasar: quítalo (unset CHECKS_ONLY) o nombra un solo grupo de {", ".join(shared)}'


def verify(selected, jobs, again=True):
    modules = load(PROJECT)
    known, started = suites(modules), time.perf_counter()
    compiling = threading.Lock()  # Compilation is already parallel inside; the lock keeps one graph walk at a time.
    def one(group):
        folder = CHECKS / group
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        begun = time.perf_counter()
        try:
            with (folder / 'log.txt').open('w') as log:
                if group == 'unit': count = run_unit(folder, log)
                elif group == 'app':
                    with compiling: count = run_app(folder, log)
                else:
                    name, test = known[group]
                    with compiling: binary = build_harness(PROJECT, name, test, log)
                    begun = time.perf_counter()
                    key = None if again else program(binary, name, test, modules)
                    if key and (last := remembered(key)):
                        red = f'; antes falló: {last["rojo"]}' if last.get('rojo') else ''
                        log.write(f'Ya pasó hoy a las {last["hora"]} con este mismo programa{red}. Para pasarlo otra vez y tener sus PNG: zsh scripts/verify.sh {group}\n')
                        print(f'{group}: OK (ya pasó hoy a las {last["hora"]} con este mismo programa: {last["comprobaciones"]} comprobaciones{red})', flush=True)
                        return True
                    try: count = run_suite(binary, folder, log, test.get('processes', 1) if ROOMY else min(4, test.get('processes', 1)))
                    except Exception as error:
                        # A failure is never a pass: it is only kept to tell it if the same program passes later.
                        if key: remember(key + '.rojo', motivo=str(error)[:300])
                        raise
                    red = key and remembered(key + '.rojo')
                    if red: print(f'⚠︎ {group}: ha fallado hoy a las {red["hora"]} y ahora pasa, sin cambiar nada. {red["motivo"]}', flush=True)
                    # Only if it is still the one that passed: someone may have been editing.
                    if key and program(binary, name, test, modules) == key: remember(key, comprobaciones=count, **({'rojo': red['motivo']} if red else {}))
            print(f'{group}: OK ({count} comprobaciones, {time.perf_counter() - begun:.1f} s)', flush=True)
            return True
        except Exception as error:
            print(f'{group}: FALLO — {error}\n  {folder}', flush=True)
            return False
    needed = [name for group in selected if group in known for name in [known[group][0], *known[group][1].get('dependencies', [])]]
    try:
        if needed: build_modules(PROJECT, needed)
    except RuntimeError as error:
        print(f'FALLO — {error}')
        return False
    with ThreadPoolExecutor(jobs) as pool: results = list(pool.map(one, sorted(selected, key=lambda g: LONGEST.index(g) if g in LONGEST else len(LONGEST))))
    print(f'{sum(results)} de {len(results)} grupos bien en {time.perf_counter() - started:.0f} s')
    return all(results)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('groups', nargs='*')
    parser.add_argument('--affected', action='store_true', help=argparse.SUPPRESS)
    parser.add_argument('--base')
    parser.add_argument('--all', action='store_true')
    parser.add_argument('--otra-vez', action='store_true', help='también lo que ya pasó hoy con este mismo programa')
    parser.add_argument('--list', action='store_true')
    parser.add_argument('--jobs', type=int, default=JOBS)
    options = parser.parse_args()
    modules = load(PROJECT)
    groups = all_groups(modules)
    if options.list:
        print('\n'.join(groups))
        return 0
    unknown = set(options.groups) - set(groups)
    if unknown: parser.error('grupos desconocidos: ' + ', '.join(sorted(unknown)) + ' (--list)')
    if why := alone(only := os.environ.get('CHECKS_ONLY'), options.groups, modules): parser.error(why)
    selected = options.groups or groups
    if options.affected and not options.all and not options.groups:
        selected = affected(changed_paths(options.base), modules)
        if not selected:
            print('Nada que comprobar: el cambio no toca código ni herramientas.')
            return 0
        print('Afectados: ' + ', '.join(selected), flush=True)
    again = options.otra_vez or bool(options.groups) or asked_apart(os.environ)
    passed = verify(selected, options.jobs, again)
    if only: print(f'Ojo: solo la parte «{only}». No vale como prueba del grupo.')
    return 0 if passed else 1


if __name__ == '__main__': sys.exit(main())
