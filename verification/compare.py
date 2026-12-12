"""Prove a named Swift regression or measure a complete module harness against Git."""
import argparse
import fcntl
import hashlib
import io
import json
from pathlib import Path
import platform
import shutil
from statistics import median
import subprocess
import sys
import tarfile
import tempfile

import bundles
from changed_paths import changed_paths
from comparison import benchmark, checked_candidate, expect_failure, require_reduction, mutate, Unproven
from evidence import changed_inputs, environment_signature
from inputs import capture, inventory
from swift_contracts import PROJECT, TEST_GROUPS
from swift_module_runner import prepare_module
from swift_harness_sources import harness_sources
from swift_registry import load, ordered
from swift_sources import sources


# Resources and helpers consumed outside native-swift by these harnesses.
RESOURCES = {'swift-desktop': ('web', 'music', 'vendor', 'native-entry', 'scripts/icon.swift',
                                'scripts/deep-work-history.py'),
             'swift-sound-adapter': ('music',)}


def fingerprint(files):
    return hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()


def base_tree(project, ref, destination, current, *, same_tests, resources=()):
    sha = subprocess.check_output(['git', 'rev-parse', '--verify', '--end-of-options', ref + '^{commit}'],
                                  cwd=project, text=True).strip()
    paths = ('native-swift', 'native/State', *resources)
    data = subprocess.check_output(['git', 'archive', sha, '--', *paths], cwd=project)
    shutil.copytree(current, destination)
    for name in paths:
        path = destination / name
        if path.is_dir():
            shutil.rmtree(path)
        else:
            path.unlink(missing_ok=True)
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        if any(not (entry.isfile() or entry.isdir()) for entry in archive):
            raise ValueError('La base contiene enlaces o entradas especiales')
        archive.extractall(destination, filter='data')
    if same_tests:
        for folder in sorted((destination / 'native-swift').rglob('tests'), reverse=True):
            if folder.is_dir():
                shutil.rmtree(folder)
        for folder in (current / 'native-swift').rglob('tests'):
            relative = folder.relative_to(current)
            if folder.is_dir() and 'tests' not in relative.parent.parts:
                shutil.copytree(folder, destination / relative)
    return sha


def module_files(tree, spec):
    registry = load(tree)
    tests = registry[spec['module']]['tests']
    if spec['tests'] not in [tests, *tests.get('suites', [])]:
        raise ValueError('El contrato de la suite difiere entre versiones')
    names = ordered(registry, [spec['module'], *spec['tests']['dependencies']])
    return [p for name in names for p in sources(tree, name, registry[name])]


def compiled_inputs(tree, spec):
    files = module_files(tree, spec) + harness_sources(tree / spec['tests']['harness'])
    return {path.relative_to(tree).as_posix() for path in files}


def require_fixed_workload(project, spec, regressions, differences):
    """The candidate cannot choose a shorter fault list or weaken an assertion."""
    harness = spec['tests']['harness']
    pinned = project.resolve() / harness / 'regressions.json'
    if regressions.resolve() != pinned or not pinned.is_file():
        raise ValueError(f'Usa la lista del grupo fijada en ambas versiones: {pinned}')
    fixed = (harness, *RESOURCES.get(spec['tests'].get('group'), ()))
    changed = [p for p in differences if any(p == f or p.startswith(f + '/') for f in fixed)]
    if changed:
        raise ValueError(f'Cambiaron las pruebas, sus datos o la lista de fallos: {changed}')


def challenge(tree, args, work, output, log, names, cases, detected):
    files = module_files(tree, TEST_GROUPS[args.group])
    for index, case in enumerate(cases):
        path, original = mutate(tree, files, case)
        try:
            run = prepare_module(tree, args.group, work / str(index), log, slot='compare-mutant')
            expect_failure(run, output / f'fault-{index}', case['expect'], names)
            detected.append(case['expect'])
            print('Detectado:', case['expect'], flush=True)
        finally:
            path.write_text(original)


def compare(args, work, output, log, report):
    current = work / 'current'
    original = capture(PROJECT, current)
    report.update(inputHash=fingerprint(original), environment=environment_signature(),
                  localChanges=changed_paths(PROJECT, 'HEAD'), arguments=sys.argv[1:],
                  head=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=PROJECT, text=True).strip(),
                  architecture=platform.machine())
    trees = {'current': current}
    cases = []
    if args.regressions:
        path = args.regressions.resolve()
        if path.is_relative_to(PROJECT) and path.relative_to(PROJECT).as_posix() in original:
            path = current / path.relative_to(PROJECT)
        cases = json.loads(path.read_text())
        if not isinstance(cases, list) or not cases:
            raise ValueError('Se requiere una lista de regresiones no vacía')
        if len({(c['source'], c['before'], c['after']) for c in cases}) != len(cases):
            raise ValueError('Hay regresiones duplicadas')
        report['regressions'] = cases
    if args.base:
        base = trees['base'] = work / 'base'
        report['base'] = base_tree(PROJECT, args.base, base, current, same_tests=args.expect is not None,
                                   resources=RESOURCES.get(args.group, ()))
        report['baseSubject'] = subprocess.check_output(
            ['git', 'show', '-s', '--format=%s', report['base']], cwd=PROJECT, text=True).strip()
        report['baseIsAncestor'] = subprocess.run(
            ['git', 'merge-base', '--is-ancestor', report['base'], report['head']], cwd=PROJECT).returncode == 0
        spec = TEST_GROUPS[args.group]
        compiled = compiled_inputs(base, spec) | compiled_inputs(current, spec)
        differences = changed_inputs(inventory(base), original)
        changes = sorted(compiled.intersection(differences))
        report['changedSwiftInputs'] = changes
        if args.target:
            require_fixed_workload(PROJECT, spec, args.regressions, differences)
            if not changes:
                raise ValueError('No hay cambios en las fuentes que compila esta suite')
    snapshots = {label: inventory(tree) for label, tree in trees.items()}
    runs = {label: prepare_module(tree, args.group, work / ('build-' + label), log, slot='compare-' + label)
            for label, tree in trees.items()}
    if args.target:
        (output / 'base').mkdir()
        reference = runs['base'](output / 'base')
        if len(set(reference)) != len(reference):
            raise ValueError('Usa nombres únicos para comparar todos los casos sin ambigüedad')
        runs['current'] = checked_candidate(runs['current'], reference)
    (output / 'current').mkdir()
    names = report['checks'] = runs['current'](output / 'current')
    if args.expect is not None:
        if not changes:
            raise Unproven('No hay cambios en el código Swift')
        expect_failure(runs['base'], output / 'base', args.expect, names)
    else:
        if args.target and reference != names:
            raise Unproven('Las versiones no ejecutan las mismas comprobaciones en el mismo orden')
        for label, tree in trees.items():
            detected = report.setdefault('detected', {})[label] = []
            challenge(tree, args, work / ('faults-' + label), output / label, log, names, cases, detected)
        if args.target:
            samples = report['pairsNs'] = []
            benchmark(runs, work, names, samples)
            require_reduction(samples, args.target)
            report['medianReductionPercent'] = 100 * (1 - median(p['current'] / p['base'] for p in samples))
    if (inventory(PROJECT) != original or environment_signature() != report['environment']
            or any(inventory(t) != snapshots[k] for k, t in trees.items())):
        raise RuntimeError('Las entradas cambiaron durante la comparación')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('group', choices=[g for g, s in TEST_GROUPS.items() if s['tests']['runner'] == 'module'])
    parser.add_argument('--base', help='Git ref for the native Swift code')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--expect', help='Exact failed check name on the base, passing here')
    mode.add_argument('--target', type=int, help='Required reduction in harness time, in percent')
    parser.add_argument('--regressions', type=Path, help='JSON mutations, each requiring an exact failed check')
    args = parser.parse_args()
    if bool(args.base) != (args.expect is not None or args.target is not None):
        parser.error('Combina --base con --expect o --target')
    if args.target is not None and not args.regressions:
        parser.error('Para medir necesitas --regressions con los defectos que deben detectar ambas versiones')
    if args.target is not None and not 0 < args.target < 100:
        parser.error('--target debe estar entre 1 y 99')
    if (args.expect is not None and args.regressions) or not (args.base or args.regressions):
        parser.error('Elige --base con --expect, --regressions o --base con --target con --regressions')
    if not __debug__:
        parser.error('La verificación requiere Python sin -O ni PYTHONOPTIMIZE')
    build = PROJECT / 'build'
    build.mkdir(exist_ok=True)
    with (build / '.verification-run.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            parser.error('Ya hay una verificación en curso')
        output = Path(tempfile.mkdtemp(dir=build, prefix='comparison-'))
        print('Evidencias:', output, flush=True)
        report = dict(group=args.group, target=args.target, expected=args.expect, verdict='sin prueba suficiente')
        code = 2
        try:
            with tempfile.TemporaryDirectory(dir=build) as temp, (output / 'run.log').open('w') as log:
                compare(args, Path(temp), output, log, report)
            report['verdict'], code = 'cumplido', 0
        except Unproven as exc:
            report.update(verdict='incumplido', reason=str(exc))
            code = 1
        except (OSError, ValueError, RuntimeError, KeyError, TypeError, subprocess.SubprocessError) as exc:
            report.update(reason=str(exc))
        finally:
            for slot in ('compare-base', 'compare-current', 'compare-mutant'):
                bundles.discard(bundles.APPS / slot)
            (output / 'comparison.json').write_text(json.dumps(report, indent=2, ensure_ascii=False) + '\n')
        print(report['verdict'], report.get('reason', ''))
        return code


if __name__ == '__main__':
    sys.exit(main())
