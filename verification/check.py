"""Verify affected groups against green content snapshots; unknown impact selects all."""
import argparse
import json
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile

from inputs import inventory
from evidence import coverage_plan, green_reports, environment_signature

from groups import GROUPS, affected_groups, impact_details

PROJECT = Path(__file__).resolve().parents[1]


def task_inventory(project: Path) -> dict[str, str | None]:
    paths = subprocess.check_output(['git', 'ls-files', '-co', '--exclude-standard', '-z'], cwd=project).decode().split('\0')
    return {name: hashlib.sha256((project / name).read_bytes()).hexdigest()
            if (project / name).is_file() else None for name in set(paths) if name}


def changes_since(baseline: dict[str, str | None], current: dict[str, str | None]) -> list[str]:
    return sorted(name for name in baseline.keys() | current.keys() if baseline.get(name) != current.get(name))


def changed_paths(base='main', working_tree=False):
    def git(*args):
        return subprocess.check_output(['git', *args], cwd=PROJECT).decode().split('\0')
    # diff includes committed branch changes, index and unstaged edits; --no-renames
    # includes both sides of moves. Untracked source files matter too.
    paths = git('diff', '--no-renames', '--name-only', '-z', 'HEAD' if working_tree else base, '--')
    paths += git('ls-files', '--others', '--exclude-standard', '-z')
    return sorted(set(filter(None, paths)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base', help='Feedback against a Git ref; default mode checks verified input snapshots')
    parser.add_argument('--working-tree', action='store_true', help='Only index/unstaged/untracked versus HEAD')
    parser.add_argument('--group', action='append', choices=GROUPS, help='Force group; unit always runs')
    parser.add_argument('--jobs', type=int, default=2)
    parser.add_argument('--dry-run', action='store_true', help='Print selection without building/running')
    baseline = parser.add_mutually_exclusive_group()
    baseline.add_argument('--snapshot', type=Path, help='Save the current task baseline without changing Git')
    baseline.add_argument('--since', type=Path, help='Compare against a task baseline, including prior dirty files')
    args = parser.parse_args()
    if args.jobs < 1: parser.error('--jobs must be positive')
    if args.snapshot:
        args.snapshot.parent.mkdir(parents=True, exist_ok=True)
        with args.snapshot.open('x') as output:
            json.dump({'project': str(PROJECT.resolve()), 'files': task_inventory(PROJECT)}, output, indent=2)
        print('Baseline: ' + str(args.snapshot))
        return
    feedback = bool(args.since or args.base or args.working_tree or args.group)
    current = inventory(PROJECT)
    environment = environment_signature()
    if not feedback:
        plan = coverage_plan(current, green_reports(PROJECT / 'verification/runtime', environment))
    else:
        if args.since:
            saved = json.loads(args.since.read_text())
            if saved.get('project') != str(PROJECT.resolve()): parser.error('El baseline pertenece a otro repositorio')
            paths = changes_since(saved['files'], task_inventory(PROJECT))
        else:
            paths = changed_paths(args.base or 'main', args.working_tree)
        selected = list(dict.fromkeys(['unit', *args.group])) if args.group else affected_groups(paths)
        plan = {'mode': 'feedback', 'changedFiles': paths, 'groups': selected,
                'selection': impact_details(paths), 'forcedGroups': args.group}
    print(json.dumps(plan, indent=2), flush=True)
    if args.dry_run:
        return
    (PROJECT / 'build').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='check-', dir=PROJECT / 'build') as directory:
        result_file = Path(directory) / 'result.json'
        subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), '--jobs', str(args.jobs),
                        '--result-file', str(result_file), *plan['groups']], cwd=PROJECT, check=True)
        result = json.loads(result_file.read_text())
        report = json.loads(Path(result['summary']).read_text())
        if (not report['sourcesUnchanged'] or inventory(PROJECT) != report['inputHashes']
                or report['environment'] != environment):
            raise RuntimeError('Las entradas cambiaron durante la comprobación; revisa y ejecuta check de nuevo.')
        if not feedback:
            if current != report['inputHashes']:
                raise RuntimeError('Las entradas cambiaron después de seleccionar las pruebas; ejecuta check de nuevo.')
            remaining = coverage_plan(current, green_reports(PROJECT / 'verification/runtime', environment))
            if remaining['missingGroups']:
                raise RuntimeError('Falta evidencia para: ' + ', '.join(remaining['missingGroups']))
            receipt = {**remaining, 'deliveryReady': True, 'summary': result['summary'],
                       'inputHashes': current, 'executedGroups': plan['groups']}
            Path(result['summary']).with_name('delivery.json').write_text(json.dumps(receipt, indent=2) + '\n')
            print('Entrega verificada por impacto: ' + result['summary'])


if __name__ == '__main__':
    main()
