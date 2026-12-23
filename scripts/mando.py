"""The Mac app in your hand without a screen: sample data, doubles for every service, and a picture after each order.

  python3 scripts/mando.py abrir NOMBRE [ejemplo|vacio|lleno|largo]   (compiles first; run it through turno.sh)
  python3 scripts/mando.py otra NOMBRE [datos]                        (la última compilada; también con turno.sh)
  python3 scripts/mando.py NOMBRE ORDEN…

  ver · zoom X Y ANCHO ALTO · tocar X Y · doble X Y · derecho X Y · pasar X Y · arrastrar X1 Y1 X2 Y2 · rueda X Y ABAJO
  tecla intro|esc|tab|espacio|cmd+z|opt+espacio… · escribir TEXTO · minutos N · sin-red · con-red · ancho W H · voz · fin

Several can be open at once, one per name; each closes by itself after five minutes without orders. Pictures: `build/mando/NOMBRE/NNN.png`, 1440×924, whose coordinates are the ones the
orders take. No window is ever on screen, so glass, shadows and animations are not in them.
"""
from pathlib import Path
import os
import shutil
import signal
import subprocess
import sys
import time

PROJECT = Path(__file__).resolve().parents[1]


def folder(name): return PROJECT / 'build/mando' / name


def ask(name, words, patience=20):
    place = folder(name)
    answer = place / 'respuesta'
    answer.unlink(missing_ok=True)
    (place / 'orden.tmp').write_text('\x1f'.join(words)); (place / 'orden.tmp').rename(place / 'orden')
    limit = time.time() + patience
    while time.time() < limit:
        if answer.exists(): return answer.read_text()
        time.sleep(0.03)
    sys.exit('la app no contesta: ábrela otra vez con «abrir»')


def close(name):
    """The one open with that name, if it is still ours: two would share the orders."""
    try: process = int((folder(name) / 'proceso').read_text())
    except (OSError, ValueError): return
    if 'checks/mando' in subprocess.run(['ps', '-o', 'command=', '-p', str(process)], capture_output=True, text=True).stdout: os.kill(process, signal.SIGTERM)


def main():
    if len(sys.argv) < 3: sys.exit(__doc__)
    if sys.argv[2] == 'fin': close(sys.argv[1]); return
    if sys.argv[1] not in ('abrir', 'otra'): print(ask(sys.argv[1], sys.argv[2:])); return
    name, data = sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else 'ejemplo'
    binary = PROJECT / 'build/debug/checks/mando'
    if sys.argv[1] == 'abrir':
        from swift_targets import build_harness
        binary = build_harness(PROJECT, 'DesktopComposition', {'group': 'mando', 'harness': 'scripts/mando', 'dependencies': []})
    close(name)
    shutil.rmtree(folder(name), ignore_errors=True); folder(name).mkdir(parents=True)
    log = (folder(name) / 'registro.txt').open('w')
    process = subprocess.Popen([str(binary), str(folder(name)), data], stdout=log, stderr=log, start_new_session=True)
    (folder(name) / 'proceso').write_text(str(process.pid))
    print(ask(name, ['ver'], 40))


if __name__ == '__main__': main()
