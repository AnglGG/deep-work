"""Checks: the groups you name, the ones your change can break, or all of them.

  zsh scripts/check.sh                  affected by the uncommitted changes (with none: by this branch since `main`)
  zsh scripts/check.sh --base REF       affected by everything since REF
  zsh scripts/check.sh --all            every group and the packaged app
  zsh scripts/verify.sh GROUP…          those groups; --list names them

A group's reports and PNGs stay in `build/checks/<group>/` until its next run.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import threading
import time

from swift_targets import build_harness, build_modules, load, ordered

PROJECT = Path(__file__).resolve().parents[1]
CHECKS = PROJECT / 'build/checks'
UNIT = ['scripts/tests', *sorted(str(p.relative_to(PROJECT)) for p in PROJECT.glob('integrations/*/tests'))]
LONGEST = ['swift-desktop', 'swift-calendar-adapter', 'swift-sync-domain', 'app', 'swift-planner-ui']  # They start first, so none is left alone at the end.
TOOLS = {'scripts/swift_targets.py', 'scripts/verify.py', 'scripts/sin_ventanas.m', 'scripts/avance.swift'}


def suites(modules):
    return {group: (name, test) for name, module in modules.items() for group, test in module['suites'].items()}


def all_groups(modules):
    return ['unit', *suites(modules), 'app']


def affected(paths, modules, project=PROJECT):
    """Groups that can break when `paths` change: a check file, its suite; a source, its module's and its users'."""
    groups = suites(modules)
    selected = set()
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
        elif path.startswith('scripts/') and not path.startswith('scripts/tests/'): selected.update({'unit', 'app'})
        elif path.startswith(('scripts/', 'integrations/')): selected.add('unit')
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
        result = subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', tests, '-t', top], cwd=PROJECT, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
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


def run_suite(binary, folder, log):
    result = subprocess.run([str(binary), str(folder)], cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, timeout=900)
    # `scripts/sin_ventanas.m`: the screen is of whoever is using this Mac, and nothing stays waiting.
    # With CHECKS_KEEP_GOING it only writes it down and goes on: it is a failure all the same.
    tried = next((line for line in (folder / 'log.txt').read_text(errors='replace').splitlines() if line.startswith('✗ la prueba intentó')), None)
    if tried or result.returncode == 97: raise RuntimeError(tried or 'intentó abrir algo en la pantalla')
    if result.returncode == -signal.SIGALRM: raise RuntimeError('pasó un rato sin avanzar ninguna comprobación y se cerró sola')
    count = 0
    for path in sorted(folder.rglob('native-*.json')):
        report = json.loads(path.read_text())
        failed = [check['name'] for check in report['checks'] if check['passed'] is not True]
        if failed or report['passed'] is not True: raise RuntimeError('; '.join(failed) or report.get('error') or 'informe fallido')
        if report['verification']['becameActive'] is not False or report['windowCountVisible'] != 0:
            raise RuntimeError('la prueba mostró una ventana o activó la app')
        count += len(report['checks'])
    if result.returncode: raise RuntimeError(f'terminó con {result.returncode}; mira {folder / "log.txt"}')
    if not (folder / 'native-module.json').is_file(): raise RuntimeError('sin informe')
    return count


def verify(selected, jobs):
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
                    count = run_suite(binary, folder, log)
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
    parser.add_argument('--list', action='store_true')
    parser.add_argument('--jobs', type=int, default=3)
    options = parser.parse_args()
    modules = load(PROJECT)
    groups = all_groups(modules)
    if options.list:
        print('\n'.join(groups))
        return 0
    unknown = set(options.groups) - set(groups)
    if unknown: parser.error('grupos desconocidos: ' + ', '.join(sorted(unknown)) + ' (--list)')
    selected = options.groups or groups
    if options.affected and not options.all and not options.groups:
        selected = affected(changed_paths(options.base), modules)
        if not selected:
            print('Nada que comprobar: el cambio no toca código ni herramientas.')
            return 0
        print('Afectados: ' + ', '.join(selected), flush=True)
    return 0 if verify(selected, options.jobs) else 1


if __name__ == '__main__': sys.exit(main())
