"""Compile the real notch offscreen: regression by default, optional manual benchmark.

Test seams expose private controller members, inject a synthetic pointer, and
suppress preference writes. The panel counts operations without ordering a window.
"""
import argparse
from contextlib import ExitStack
import fcntl
from pathlib import Path
import platform
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[3]


def replace_once(source, old, new):
    assert source.count(old) == 1, f'Expected exactly one test seam: {old!r}'
    return source.replace(old, new)


def prepare_source(source, no_progress_animation=False):
    for old, new in (
        ('private var panel:', 'var panel:'),
        ('private var mouseTimer:', 'var mouseTimer:'),
        ('private func stopMouseTracking()', 'func stopMouseTracking()'),
        ('private func trackMouse()', 'func trackMouse()'),
        ('            UserDefaults.standard.set(enabled, forKey: "notchEnabled")\n', ''),
        ('NSEvent.mouseLocation', 'notchTestMouse'),
        ('UserDefaults.standard', 'UserDefaults(suiteName: "test.deepwork.notch.' + uuid.uuid4().hex + '")!'),
    ):
        source = replace_once(source, old, new)
    assert 'UserDefaults.standard' not in source
    if no_progress_animation:
        source = replace_once(source, '.animation(reduceMotion ? nil : .linear(duration: 0.95), value: progress)', '')
    return source


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--source', type=Path, default=ROOT / 'native/Notch/notch.swift')
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--no-progress-animation', action='store_true')
    p.add_argument('--bench', action='store_true')
    p.add_argument('--expanded', action='store_true')
    p.add_argument('--runner-snapshot', action='store_true', help='Regression in the runner-owned immutable input snapshot')
    a = p.parse_args()
    if a.runner_snapshot:
        # The parent owns the repository verification lock; outputs here are private.
        assert ROOT.name == 'inputs' and ROOT.parent.parent.name == 'runtime'
        assert a.source.resolve() == (ROOT / 'native/Notch/notch.swift').resolve()
        assert not a.bench and not a.no_progress_animation
    a.output.mkdir(parents=True, exist_ok=True)
    with ExitStack() as stack:
        if not a.runner_snapshot:
            for name in ('.verification-run.lock', '.build.lock'):
                lock = stack.enter_context((ROOT / 'build' / name).open('a'))
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        swift = a.output / 'notch.swift'
        swift.write_text(prepare_source(a.source.read_text(), a.no_progress_animation))
        binary = a.output / 'notch-updates'
        subprocess.run(['xcrun', 'swiftc', '-O', '-target', platform.machine() + '-apple-macosx14.0',
                        '-framework', 'AppKit', '-framework', 'SwiftUI', str(ROOT / 'native/Protocol/BridgeProtocol.swift'),
                        str(swift), str(ROOT / 'native/Notch/tests/notch-updates.swift'), '-o', str(binary)], check=True)
        result = subprocess.run([str(binary)] + (['--bench'] if a.bench else []) + (['--expanded'] if a.expanded else []),
                                capture_output=True, text=True, timeout=45)
        (a.output / 'result.json').write_text(result.stdout)
        (a.output / 'stderr.log').write_text(result.stderr)
        print(result.stdout)
        return result.returncode


if __name__ == '__main__':
    raise SystemExit(main())
