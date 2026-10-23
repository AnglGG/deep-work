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

from groups import GROUPS, QUICK_GROUPS, affected_groups, impact_details, feedback_groups
from contracts import MODULES
from preflight import record_review, require_review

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
    parser.add_argument('--quick', action='store_true', help='Only module feedback groups; no delivery receipt')
    parser.add_argument('--prepare', action='store_true', help='Module feedback plus affected visual groups; no delivery receipt')
    parser.add_argument('--contracts', action='store_true', help='Show ownership/state/API and verification contracts')
    parser.add_argument('--record-review', type=Path, help='Record reviewed frozen inputs after green quick feedback')
    parser.add_argument('--note', default='', help='What the reviewer actually checked')
    parser.add_argument('--visual-evidence', type=Path, action='append', default=[], help='Reviewed PNG from a current green group')
    parser.add_argument('--review', type=Path, help='Explicit preflight record; defaults to a matching build/reviews/*.json')
    baseline = parser.add_mutually_exclusive_group()
    baseline.add_argument('--snapshot', type=Path, help='Save the current task baseline without changing Git')
    baseline.add_argument('--since', type=Path, help='Compare against a task baseline, including prior dirty files')
    args = parser.parse_args()
    if args.jobs < 1: parser.error('--jobs must be positive')
    if args.quick and args.prepare: parser.error('Elige --quick o --prepare')
    if args.group and (args.quick or args.prepare): parser.error('--group no se combina con --quick/--prepare')
    if args.record_review and (args.quick or args.prepare or args.group): parser.error('Registra la revisión después del feedback, en otro comando')
    if args.contracts:
        print(json.dumps(MODULES, indent=2, ensure_ascii=False))
        return
    if args.snapshot:
        args.snapshot.parent.mkdir(parents=True, exist_ok=True)
        with args.snapshot.open('x') as output:
            json.dump({'project': str(PROJECT.resolve()), 'files': task_inventory(PROJECT)}, output, indent=2)
        print('Baseline: ' + str(args.snapshot))
        return
    feedback = bool(args.since or args.base or args.working_tree or args.group or args.quick or args.prepare)
    current = inventory(PROJECT)
    environment = environment_signature()
    if args.record_review:
        if args.since:
            saved = json.loads(args.since.read_text())
            if saved.get('project') != str(PROJECT.resolve()): parser.error('El baseline pertenece a otro repositorio')
            paths = changes_since(saved['files'], task_inventory(PROJECT))
        else:
            paths = changed_paths(args.base or 'HEAD', args.working_tree)
        record_review(PROJECT, args.record_review, paths, args.note, args.visual_evidence, environment)
        print('Revisión registrada: ' + str(args.record_review))
        return
    if not feedback:
        plan = coverage_plan(current, green_reports(PROJECT / 'verification/runtime', environment))
    else:
        if args.since:
            saved = json.loads(args.since.read_text())
            if saved.get('project') != str(PROJECT.resolve()): parser.error('El baseline pertenece a otro repositorio')
            paths = changes_since(saved['files'], task_inventory(PROJECT))
        else:
            paths = changed_paths(args.base or ('HEAD' if args.quick or args.prepare else 'main'), args.working_tree)
        selected = feedback_groups(paths, visual=args.prepare) if args.quick or args.prepare else (
            list(dict.fromkeys(['unit', *args.group])) if args.group else affected_groups(paths))
        plan = {'mode': 'feedback', 'changedFiles': paths, 'groups': selected,
                'selection': impact_details(paths), 'forcedGroups': args.group}
    print(json.dumps(plan, indent=2), flush=True)
    if args.dry_run:
        return
    review = None
    if not feedback and set(plan['groups']) - QUICK_GROUPS:
        review = require_review(PROJECT, current, environment, args.review)
        print('Revisión vigente: ' + str(review), flush=True)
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
                       'inputHashes': current, 'executedGroups': plan['groups'], 'review': str(review) if review else None}
            Path(result['summary']).with_name('delivery.json').write_text(json.dumps(receipt, indent=2) + '\n')
            print('Entrega verificada por impacto: ' + result['summary'])


if __name__ == '__main__':
    main()
