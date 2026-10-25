"""Explicitly opt-in visible latency probe; not imported or run by verification groups."""
import argparse
from pathlib import Path
import subprocess
import sys

PROJECT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(PROJECT / 'scripts'))
sys.path.insert(0, str(PROJECT / 'verification'))
from swift_registry import load, ordered
from swift_targets import build
from desktop_bundle import desktop_bundle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--allow-visible', action='store_true', required=True)
    parser.add_argument('--no-window-captures', action='store_true')
    parser.add_argument('--calendar-workload', action='store_true')
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    root = args.output.resolve()
    root.mkdir(parents=True, exist_ok=False)
    harness = Path(__file__).resolve().parent.parent
    with (root / 'diagnostic.log').open('w') as log:
        modules = root / 'modules'
        build(PROJECT, modules, log, module='DesktopComposition')
        binary = modules / 'VisibleLatency'
        command = ['xcrun', 'swiftc', '-O', '-I', str(modules), '-L', str(modules)]
        command += ['-l' + name for name in ordered(load(PROJECT), ['DesktopComposition'])]
        command += ['-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
                    '-Xlinker', '-rpath', '-Xlinker', str(modules)]
        command += [str(harness / name) for name in ['Fixtures.swift', 'LatencyFixture.swift', 'CalendarLatencyFixture.swift', 'ParityInteraction.swift']]
        command += [str(path) for path in sorted((harness / 'diagnostics').glob('*.swift'))]
        subprocess.run(command + ['-o', str(binary)], check=True, stdout=log, stderr=log)
        entry = desktop_bundle(PROJECT, root, binary, log)
        command = [str(entry), str(root)]
        if args.no_window_captures:
            command.append('--no-window-captures')
        if args.calendar_workload:
            command.append('--calendar-workload')
        subprocess.run(command, check=True, stdout=log, stderr=log, timeout=60)
    print(root / 'diagnostic.json')


if __name__ == '__main__':
    main()
