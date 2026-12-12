"""Verify affected groups against green content snapshots; unknown impact selects all."""
import json
from pathlib import Path

from inputs import inventory
from evidence import coverage_plan, green_reports, environment_signature

from groups import QUICK_GROUPS, affected_groups, impact_details, feedback_groups
from contracts import MODULES
from task_inventory import task_inventory
from changes_since import changes_since
from changed_paths import changed_paths
from parse_check_arguments import parse_check_arguments
from execute_check import execute_check
from preflight import record_review, require_review

PROJECT = Path(__file__).resolve().parents[1]


def main() -> None:
    parser, args = parse_check_arguments()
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
    # Planning a diff needs only Git and the registry, including on a Linux checkout.
    if not (feedback and args.dry_run):
        current = inventory(PROJECT)
        environment = environment_signature()
    if args.record_review:
        if args.since:
            saved = json.loads(args.since.read_text())
            if saved.get('project') != str(PROJECT.resolve()): parser.error('El baseline pertenece a otro repositorio')
            paths = changes_since(saved['files'], task_inventory(PROJECT))
        else:
            paths = changed_paths(PROJECT, args.base or 'HEAD', args.working_tree)
        record_review(PROJECT, args.record_review, paths, args.note, args.visual_evidence, environment)
        print('Revisión registrada: ' + str(args.record_review))
        return
    if not feedback:
        plan = coverage_plan(current, green_reports(PROJECT / 'verification/runtime', environment, current=current))
    else:
        if args.since:
            saved = json.loads(args.since.read_text())
            if saved.get('project') != str(PROJECT.resolve()): parser.error('El baseline pertenece a otro repositorio')
            paths = changes_since(saved['files'], task_inventory(PROJECT))
        else:
            paths = changed_paths(PROJECT, args.base or ('HEAD' if args.quick or args.prepare else 'main'), args.working_tree)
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
    execute_check(PROJECT, plan, jobs=args.jobs, current=current, environment=environment, review=review)


if __name__ == '__main__':
    main()
