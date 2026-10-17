"""Fast feedback; the full verification suite is still the integration gate."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

from groups import GROUPS, affected_groups

PROJECT = Path(__file__).resolve().parents[1]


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
    parser.add_argument('--base', default='main', help='Git ref to compare with (default: main)')
    parser.add_argument('--working-tree', action='store_true', help='Only index/unstaged/untracked versus HEAD')
    parser.add_argument('--group', action='append', choices=GROUPS, help='Force group; unit always runs')
    parser.add_argument('--jobs', type=int, default=2)
    parser.add_argument('--dry-run', action='store_true', help='Print selection without building/running')
    args = parser.parse_args()
    if args.jobs < 1: parser.error('--jobs must be positive')
    paths = changed_paths(args.base, args.working_tree)
    selected = list(dict.fromkeys(['unit', *args.group])) if args.group else affected_groups(paths)
    print(json.dumps({'changedFiles': paths, 'groups': selected}, indent=2), flush=True)
    if not args.dry_run:
        subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), '--jobs', str(args.jobs), *selected], cwd=PROJECT, check=True)


if __name__ == '__main__':
    main()
