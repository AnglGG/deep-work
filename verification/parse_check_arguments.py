"""Arguments and incompatible-mode validation for check.sh."""
import argparse
from pathlib import Path
from groups import GROUPS


def parse_check_arguments() -> tuple[argparse.ArgumentParser, argparse.Namespace]:
    parser = argparse.ArgumentParser(description="Verify current evidence or selected feedback")
    baseline = parser.add_mutually_exclusive_group()
    baseline.add_argument('--base', help='Feedback against a Git ref; default mode checks verified input snapshots')
    baseline.add_argument('--working-tree', action='store_true', help='Only index/unstaged/untracked versus HEAD')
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
    baseline.add_argument('--snapshot', type=Path, help='Save the current task baseline without changing Git')
    baseline.add_argument('--since', type=Path, help='Compare against a task baseline, including prior dirty files')
    args = parser.parse_args()
    if args.dry_run and (args.record_review or args.snapshot):
        parser.error('--dry-run no guarda baselines ni revisiones')
    if args.jobs < 1: parser.error('--jobs must be positive')
    if args.quick and args.prepare: parser.error('Elige --quick o --prepare')
    if args.group and (args.quick or args.prepare): parser.error('--group no se combina con --quick/--prepare')
    if args.record_review and (args.quick or args.prepare or args.group): parser.error('Registra la revisión después del feedback, en otro comando')
    return parser, args
