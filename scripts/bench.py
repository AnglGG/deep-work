"""Measures the whole app with a temporary copy of Ángel's data: memory, CPU at rest and milliseconds to paint each daily gesture.

  zsh scripts/turno.sh python3 scripts/bench.py [--idle SECONDS] [--no-gestures] [--map] [--out FILE]

The copy lives in a private temporary folder and is deleted at the end, also on failure. Google and the task origins are
doubles; no window is ordered in. A hidden window has no surfaces on screen, so add the screen's own to the footprint.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from swift_targets import build_harness, load

PROJECT = Path(__file__).resolve().parents[1]
DATA = Path.home() / 'Library/Application Support/Deep Work'
COPIED = ['state.json', 'Calendar/google-calendar-cache.json', 'Organizer/tasks.json', 'Organizer/organizer-state.json']


def use_google_ids(data):
    """The settings name Google's calendars by their macOS copies, which the run does not read: the copy names them by Google's."""
    state, cache = data / 'state.json', data / 'Calendar/google-calendar-cache.json'
    if not state.exists() or not cache.exists(): return
    settings, raw = json.loads(state.read_text())['settings'], json.loads(cache.read_text())['rawByCalendar']
    read = sorted(raw, key=lambda name: -len(raw[name]))
    old = sorted(settings.get('calendarVisibleIDs', []), key=lambda name: name != settings.get('calendarID'))
    text = state.read_text()
    for before, after in zip(old, read): text = text.replace(before, after)
    state.write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--idle', type=int, default=60)
    parser.add_argument('--no-gestures', action='store_true')
    parser.add_argument('--map', action='store_true', help='also print the memory map and the heap by class')
    parser.add_argument('--hold', type=int, default=0, help='seconds to keep the process alive at the end, for other tools')
    parser.add_argument('--sample', action='store_true', help='also print where the main thread spends the gestures')
    parser.add_argument('--out', type=Path)
    options = parser.parse_args()
    binary = build_harness(PROJECT, 'DesktopComposition', {'group': 'bench', 'harness': 'scripts/bench', 'dependencies': []}, release=True)
    folder = Path(tempfile.mkdtemp(prefix='deep-work-bench-'))  # 0700
    try:
        for name in COPIED:
            if (DATA / name).exists():
                (folder / 'data' / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(DATA / name, folder / 'data' / name)
        use_google_ids(folder / 'data')
        report = folder / 'report.json'
        process = subprocess.Popen([str(binary), str(folder / 'data'), str(report)], stdout=subprocess.PIPE, text=True, env={**os.environ, 'CHECKS_LIMIT': '3600',
            'BENCH_IDLE': str(options.idle), 'BENCH_GESTURES': '0' if options.no_gestures else '1', 'BENCH_HOLD': str(options.hold or (60 if options.map else 0))})
        sampler = subprocess.Popen(['sample', str(process.pid), '25', '1', '-mayDie', '-file', str(folder / 'sample.txt')], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) if options.sample else None
        try:
            for line in process.stdout:
                if line.strip() == 'listo': print('listo' if options.hold else '', flush=True); break
                print(line, end='')
            if options.map:
                print(subprocess.run(['footprint', '-p', str(process.pid)], capture_output=True, text=True).stdout)
                heap = subprocess.run(['heap', '-s', str(process.pid)], capture_output=True, text=True).stdout
                print('\n'.join(heap.splitlines()[:90]))
            if options.hold: process.wait()
        finally:
            if sampler: sampler.wait(); shutil.copy(folder / 'sample.txt', PROJECT / 'build/medidas/sample.txt')
            process.terminate(); process.wait()
        value = json.loads(report.read_text())
    finally:
        shutil.rmtree(folder)
    if options.out: options.out.parent.mkdir(parents=True, exist_ok=True); options.out.write_text(json.dumps(value, indent=1, ensure_ascii=False))
    for key in ('footprintAfterLaunch', 'footprintIdle', 'footprintAfterUse'):
        if key in value: print(f'{key}: {value[key] / 1048576:.1f} MB')
    if 'idleCPUPerSecond' in value: print(f'CPU en reposo: {value["idleCPUPerSecond"]:.2f} ms/s en {value["idleSeconds"]:.0f} s ({value["googleCalls"]} consultas a Google)')
    print(f'{value["tasks"]} tareas, {value["calendarEvents"]} eventos a la vista (calendario: {value["calendar"].strip()}), {value["visibleWindows"]} ventanas visibles')
    for gesture in value.get('gestures', []): print(f'  {gesture["name"]:34} {gesture["median"]:7.1f} ms   peor {gesture["worst"]:.1f} ms')


if __name__ == '__main__': main()
