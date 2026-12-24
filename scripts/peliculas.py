"""The iPhone's changes, frame by frame: recorded in the simulator and looked at by itself (`ios/UITests/FilmTests.swift`).

  zsh ios/peliculas.sh               record and look, or say when they were right with this same content
  zsh ios/peliculas.sh --otra-vez    look again anyway
  zsh ios/peliculas.sh --mirar <carpeta>   only look at films already exported

Says which film is wrong and when. What it cannot see: whether a movement is pretty.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import recorridos  # It says in which simulator: the one that the turn gives (`TURNO_SIMULADOR`).

PROJECT = recorridos.PROJECT
SEEN = Path.home() / 'Library/Caches/deep-work-peliculas'
RESULT = 'build/peliculas.xcresult'
WIDTH, HEIGHT, RATE = 150, 326, 60
NAMES = {'testCaptura': 'Apuntar', 'testTerminar': 'Terminar un bloque', 'testPestana': 'Cambiar de pestaña', 'testDia': 'Cambiar de día', 'testFicha': 'Abrir una ficha',
         'testCompletar': 'Completar', 'testZAbrir': 'Abrir la app'}
# Bands of the screen, in rows of HEIGHT. What is in the first never empties on the way from one still picture to the next.
CONTENT = (60, 240)
# Above this a picture is another one: a clock that ticks or a glow that goes out stay under it, a line of text that changes is twenty times it.
MOVES = 0.3
# What is written there changes at once: fading, two texts are read together.
AT_ONCE = {'testTerminar': {'los avisos de arriba': (88, 96)}}


def ink(frame, band):
    """How much is drawn: the steps between neighbours, as letters and edges have."""
    count = 0
    for y in range(*band):
        row = frame[y * WIDTH:(y + 1) * WIDTH]
        count += sum(1 for a, b in zip(row, row[1:]) if abs(a - b) > 14)
    return count


def moves(pictures, band):
    """How much each picture of `band` differs from the one before, 0…255."""
    first, last = band[0] * WIDTH, band[1] * WIDTH; found = [0]
    for one, other in zip(pictures, pictures[1:]):
        found.append(0 if one == other else sum(abs(a - b) for a, b in zip(one[first:last:3], other[first:last:3])) / len(one[first:last:3]))
    return found


def stills(moving, least=int(0.25 * RATE)):
    """Where the picture stays: [(first, last)]. A caret or a clock that ticks is still."""
    found, start = [], 0
    for index in range(1, len(moving) + 1):
        if index == len(moving) or moving[index] > MOVES:
            if index - start >= least: found.append((start, index - 1))
            start = index
    return found


def holes(series, pictures, longest=int(1.1 * RATE)):
    """Between two still pictures, the frames where most of both is gone: [(first, last)]. The hole may stay still too, up to `longest`: the films
    rest longer than that on what is meant to be there. All but empty is a hole however long it lasts."""
    found, bare = [], 0.12 * max((series[a] for a, _ in pictures), default=0)
    for index, value in enumerate(series):
        if value < bare:
            if found and found[-1][1] == index - 1: found[-1] = (found[-1][0], index)
            else: found.append((index, index))
    for at, (_, a) in enumerate(pictures):
        for b, _ in pictures[at + 1:]:
            if b - a > 2 * longest: break
            floor = 0.5 * min(series[a], series[b])
            low = [index for index in range(a, b + 1) if series[index] < floor]
            if low and low[-1] - low[0] < longest and not any(first <= low[0] <= last for first, last in found): found.append((low[0], low[-1]))
    return found


def arrives(series, pictures, most=int(0.6 * RATE)):
    """The app comes in: from the end of its dark first picture to all it has, in `most` frames, and nothing goes away after."""
    if not pictures: return [(0, len(series) - 1)]
    last = series[pictures[-1][0]]; dark = next((index for index in range(pictures[-1][0]) if series[index] < 0.3 * last), None)
    if dark is None: return []
    lit = next(index for index in range(dark, len(series)) if series[index] >= 0.3 * last)
    whole = next(index for index in range(lit, len(series)) if series[index] >= 0.9 * last)
    late = [(lit, whole)] if whole - lit > most else []
    return late + [(first + whole, end + whole) for first, end in holes(series[whole:], [(max(a - whole, 0), b - whole) for a, b in pictures if b >= whole])]


def slow(moving, most=3):
    """Between two still pictures, more than `most` frames that move."""
    found = []
    for (_, a), (b, _) in zip(stills(moving), stills(moving)[1:]):
        if sum(value > MOVES for value in moving[a + 1:b + 1]) > most: found.append((a, b))
    return found


def frames(video):
    # The filter, not the output's rate: Xcode's films have uneven times, and there half the pictures were lost.
    raw = subprocess.run(['ffmpeg', '-loglevel', 'error', '-i', str(video), '-vf', f'fps={RATE},scale={WIDTH}:{HEIGHT},format=gray', '-fps_mode', 'passthrough', '-f', 'rawvideo', '-'],
                         capture_output=True, check=True).stdout
    size = WIDTH * HEIGHT
    return [raw[at:at + size] for at in range(0, len(raw) - size + 1, size)]


def inks(pictures, band):
    """The same picture is not counted twice."""
    series = []
    for index, picture in enumerate(pictures):
        series.append(series[-1] if index and picture == pictures[index - 1] else ink(picture, band))
    return series


def same(one, other): return sum(abs(a - b) for a, b in zip(one[::7], other[::7])) < 2 * len(other[::7])


def between(pictures, ready, end):
    """From where `ready`, the picture just before the first touch, is first seen, to where `end`, the last one, is last seen: (from, to)."""
    start = 0 if ready is None else next((index for index, picture in enumerate(pictures) if same(picture, ready)), None)
    stop = len(pictures) if end is None else next((index + 1 for index in range(len(pictures) - 1, -1, -1) if same(pictures[index], end)), None)
    return start, stop


def wrong(test, pictures, ready=None, end=None):
    skip, stop = between(pictures, ready, end)
    if skip is None: return ['no se ve la pantalla de antes del primer toque']
    if stop is None or stop <= skip: return ['no se ve la pantalla del final']
    pictures = pictures[skip:stop]
    def when(span): return f'del segundo {(span[0] + skip) / RATE:.2f} al {(span[1] + skip) / RATE:.2f}'.replace('.', ',')
    content, quiet = inks(pictures, CONTENT), stills(moves(pictures, CONTENT))
    if len(quiet) < 2: return ['no pasa nada, o la imagen no llega a quedarse quieta']
    # Opening, the dark picture between iOS and the app is iOS's.
    if test == 'testZAbrir': return [f'la app tarda en aparecer entera {when(span)}' for span in arrives(content, quiet)]
    found = [f'el contenido desaparece {when(span)}' for span in holes(content, quiet)]
    for what, band in AT_ONCE.get(test, {}).items():
        series, moving = inks(pictures, band), moves(pictures, band)
        if min(series[a] for a, _ in stills(moving) or [(0, 0)]) < 30: found.append(f'{what}: ahí ya no hay texto, la franja que se mira hay que moverla')
        found += [f'{what}: un texto se funde con otro {when(span)}' for span in slow(moving)]
    return found


def look(folder):
    """Every film of `folder`. How many were right, or 0 if any was not or is missing."""
    films = {}
    for test in json.loads((folder / 'manifest.json').read_text()):
        name = re.sub(r'\(\)$', '', test['testIdentifier'].split('/')[-1])
        ready, end = (next((folder / item['exportedFileName'] for item in test['attachments'] if item['suggestedHumanReadableName'].startswith(mark)), None) for mark in ('listo', 'fin'))
        for item in test['attachments']:
            if item['exportedFileName'].endswith('.mp4'): films[name] = folder / item['exportedFileName'], ready, end
    bad = 0
    for test in films.keys() - NAMES.keys(): print(f'✗ {test}: tiene película y nadie la mira (NAMES)'); bad += 1
    for test, name in NAMES.items():
        if test not in films: print(f'✗ {name}: no hay película'); bad += 1; continue
        film, *marks = films[test]; faults = wrong(test, frames(film), *(mark and frames(mark)[0] for mark in marks))
        for fault in faults: print(f'✗ {name}: {fault} · {film}')
        if not faults: print(f'✓ {name}')
        bad += bool(faults)
    print('Películas: todas se ven bien.' if not bad else f'Películas: {bad} mal.')
    return 0 if bad else len(NAMES)


def cut(report, run=subprocess.run):
    """[(film, why)] of those whose steps did not end: what there is of them may look right."""
    read = run(['xcrun', 'xcresulttool', 'get', 'test-results', 'summary', '--path', report], cwd=PROJECT, capture_output=True, text=True)
    failures = json.loads(read.stdout).get('testFailures', []) if not read.returncode else []
    return [(re.sub(r'\(\)$', '', f.get('testName', '?')), f.get('failureText', '').split('\n')[0][:160]) for f in failures] or [('?', 'sin decir por qué')]


def record(udid):
    folder = PROJECT / 'build/peliculas'
    for old in (RESULT, 'build/peliculas'): subprocess.run(['rm', '-rf', old], cwd=PROJECT, check=True)
    code = subprocess.run(['zsh', 'ios/build.sh', '-quiet', '-resultBundlePath', RESULT, '-only-testing:DeepWorkUITests/FilmTests', 'test'], cwd=PROJECT,
                          env={**os.environ, 'ESQUEMA': 'Peliculas', 'DESTINO': f'platform=iOS Simulator,id={udid}'}).returncode
    if subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', RESULT, '--output-path', str(folder)], cwd=PROJECT, capture_output=True).returncode:
        print(f'Películas: FALLO, no hay informe (código {code}).'); return 0
    right = look(folder)
    if code:
        for name, why in cut(RESULT): print(f'✗ {NAMES.get(name, name)}: no se grabó entera, {why}')
        print('Películas: no vale, alguna se quedó a medias.')
    return 0 if code else right


def main(arguments):
    if arguments[:1] == ['--mirar'] and len(arguments) == 2: return 0 if look(Path(arguments[1])) else 1
    if set(arguments) - {'--otra-vez', '--con-turno'}: raise SystemExit(__doc__)
    again, inside = '--otra-vez' in arguments, '--con-turno' in arguments
    used, udid = recorridos.tools(); used.append(Path(__file__).read_text())
    def turn():
        code = subprocess.run(['zsh', 'scripts/turno.sh', 'zsh', str(PROJECT / 'ios/peliculas.sh'), '--con-turno', *(['--otra-vez'] if again else [])], cwd=PROJECT,
                              env={**os.environ, 'TURNO_IPHONE': '1'}).returncode
        sys.exit(code)
    return 0 if recorridos.once(PROJECT, used, (lambda: record(udid)) if inside else turn, SEEN, again, 'Películas') else 1


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
