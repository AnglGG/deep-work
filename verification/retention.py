"""Bound the disk used by finished verification runs without losing reusable evidence.

Every run keeps its `summary.json` (green-evidence reuse reads it) and `delivery.json`
(the delivery receipt), and every file a review in `build/reviews/` cites as visual
evidence (preflight re-hashes them). The newest runs stay complete; older ones lose
their screenshots, builds and frozen inputs. Only run folders written by the runner
are touched: `apps/` and any other folder under runtime are left alone.

Usage: retention.py [--dry-run] [--keep N] [runtime-dir]
"""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import sys

KEEP_COMPLETE = 3
RUN_NAME = re.compile(r'\d{8}-\d{6}-\d{6}-[0-9a-f]{8}')
KEPT_FILES = ('summary.json', 'delivery.json')
RUNTIME = Path(__file__).resolve().parent / 'runtime'


def cited_evidence(reviews: Path) -> set[Path]:
    cited = set()
    for review in reviews.glob('*.json'):
        try:
            cited.update(Path(name).resolve() for name in json.loads(review.read_text()).get('visualEvidence', {}))
        except (OSError, ValueError, TypeError, AttributeError):
            continue  # An unreadable review cannot pass preflight, so it protects nothing.
    return cited


def prune_run(run: Path, protected: set[Path], dry_run=False) -> int:
    """Remove a run's heavy artifacts; returns the bytes freed (or that would be)."""
    freed = 0
    keep = {run / name for name in KEPT_FILES}
    for directory, children, files in os.walk(run, topdown=False):
        directory = Path(directory)
        for name in files + [child for child in children if (directory / child).is_symlink()]:
            path = directory / name
            if path in keep or path.resolve() in protected:
                continue
            try:
                size = path.lstat().st_size
                if not dry_run: path.unlink()
                freed += size
            except OSError:
                continue
        if directory != run and not dry_run:
            try:
                directory.rmdir()  # Only succeeds when nothing protected remains inside.
            except OSError:
                pass
    return freed


def prune(runtime: Path, reviews: Path, keep=KEEP_COMPLETE, current: Path | None = None, dry_run=False) -> int:
    runs = sorted((path for path in runtime.iterdir() if path.is_dir() and not path.is_symlink()
                   and RUN_NAME.fullmatch(path.name)), reverse=True) if runtime.is_dir() else []
    protected = cited_evidence(reviews)
    old = [run for run in runs[keep:] if current is None or run.resolve() != current.resolve()]
    return sum(prune_run(run, protected, dry_run) for run in old)


def prune_safely(runtime: Path, current: Path) -> None:
    """Called by the runner while it holds the run lock; never fails the verification."""
    try:
        freed = prune(runtime, runtime.parent.parent / 'build/reviews', current=current)
        if freed:
            print(f'Retención: {freed / 2**20:.0f} MB liberados de ejecuciones antiguas', flush=True)
    except Exception as error:  # noqa: BLE001 - cleanup must not change the verification outcome.
        print('Retención omitida: ' + str(error), file=sys.stderr, flush=True)


def main(args):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('runtime', nargs='?', type=Path, default=RUNTIME)
    parser.add_argument('--keep', type=int, default=KEEP_COMPLETE)
    parser.add_argument('--dry-run', action='store_true')
    options = parser.parse_args(args)
    if options.keep < 1: parser.error('--keep debe ser positivo')
    runtime = options.runtime.resolve()
    worktree = runtime.parent.parent
    reviews = worktree / 'build/reviews'
    if options.dry_run:
        freed = prune(runtime, reviews, options.keep, dry_run=True)
    else:
        (worktree / 'build').mkdir(exist_ok=True)
        with (worktree / 'build/.verification-run.lock').open('w') as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                print('Hay una verificación en curso; no se limpia nada.', file=sys.stderr)
                return 1
            freed = prune(runtime, reviews, options.keep)
    print(f"{'Se liberarían' if options.dry_run else 'Liberados'} {freed / 2**20:.0f} MB en {runtime}")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
