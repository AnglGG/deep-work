"""deep-work-t3: Deep Work ↔ T3 from the terminal or from a T3 thread. Every command prints JSON."""
import argparse
from datetime import date
import json
import os
from pathlib import Path
import sys

from . import activity, report, server
from .bridge import Bridge, BridgeError
from .control import DeepWork
from .store import Store

LAUNCHER = str(Path(__file__).resolve().parent.parent / "deep-work-t3")


def output(value):
    json.dump(value, sys.stdout, ensure_ascii=False, indent=1)
    sys.stdout.write("\n")


def build():
    deep_work = DeepWork(os.environ.get("DEEP_WORK_CONTROL_DIR") or DeepWork().directory)
    store = Store(os.environ.get("DEEP_WORK_T3_HOME") or Store().home)
    if not os.environ.get("DEEP_WORK_T3_HOME"):
        try:
            store.save_launcher(LAUNCHER)  # Lets Deep Work and the skills find this launcher, wherever it lives.
        except OSError:
            pass
    return Bridge(deep_work, store, LAUNCHER)


def read_json(path):
    with (sys.stdin if path == "-" else open(path, encoding="utf-8")) as stream:
        return json.load(stream)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="deep-work-t3", description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    serve = commands.add_parser("serve", help="Panel local y vigilante de cierres")
    serve.add_argument("--port", type=int, default=server.DEFAULT_PORT)
    commands.add_parser("status", help="Sesión en curso y última terminada")
    commands.add_parser("tasks", help="Tareas abiertas de Deep Work (hoy primero)")
    commands.add_parser("projects", help="Proyectos de Deep Work")
    start = commands.add_parser("start", help="Empezar foco")
    start.add_argument("--minutes", type=int, default=60)
    start.add_argument("--objective", default="")
    start.add_argument("--kind", choices=("deep", "shallow"), default="deep")
    start.add_argument("--task")
    start.add_argument("--project")
    for name in ("pause", "resume", "finish"):
        commands.add_parser(name)
    commands.add_parser("closings", help="Sesiones de la última semana y su cierre")
    info = commands.add_parser("close-info", help="Todo lo necesario para cerrar una sesión")
    info.add_argument("session")
    launch = commands.add_parser("close", help="Abrir en T3 el hilo de cierre de una sesión")
    launch.add_argument("session")
    auto = commands.add_parser("auto-close", help="Lo llama Deep Work al terminar una sesión (según ajustes)")
    auto.add_argument("session")
    complete = commands.add_parser("complete-close", help="Guardar el resultado del cierre (nota en Deep Work)")
    complete.add_argument("session")
    complete.add_argument("--result", required=True, help="Archivo JSON o - para leer de la entrada")
    complete.add_argument("--check", action="store_true", help="Solo comprobar el resultado y que la nota cabe; no escribe nada")
    skip = commands.add_parser("skip-close", help="No cerrar esta sesión")
    skip.add_argument("session")
    project = commands.add_parser("set-project", help="Proyecto de una sesión")
    project.add_argument("session")
    project.add_argument("project")
    seen = commands.add_parser("activity", help="Actividad de T3 en una franja")
    seen.add_argument("start")
    seen.add_argument("end")
    week = commands.add_parser("week", help="Informe semanal (lunes a domingo)")
    week.add_argument("--date", type=date.fromisoformat)
    week.add_argument("--markdown", action="store_true")
    pair = commands.add_parser("pair", help="Vincular con T3 (enlace de Ajustes → Acceso remoto)")
    pair.add_argument("link", nargs="?", help="Enlace de vinculación; si falta, se lee de DEEP_WORK_T3_PAIRING o la entrada")
    commands.add_parser("unpair")
    settings = commands.add_parser("settings", help="Ver o cambiar ajustes")
    settings.add_argument("--auto-close", choices=("on", "off"))
    settings.add_argument("--min-minutes", type=int)
    settings.add_argument("--close-project")
    args = parser.parse_args(argv)
    bridge = build()
    try:
        if args.command == "serve":
            def ready(_):
                output({"ok": True, "url": "http://127.0.0.1:%d/" % args.port})
                sys.stdout.flush()
            if not server.serve(bridge, args.port, ready):
                output({"ok": True, "url": "http://127.0.0.1:%d/" % args.port, "alreadyRunning": True})
            return 0
        value = run(bridge, args)
    except BridgeError as error:
        output({"ok": False, "error": error.code, "message": error.message})
        return 1
    if value is not None:
        output(dict({"ok": True}, **value))
    return 0


def run(bridge, args):
    command = args.command
    if command == "status":
        focus = bridge.status()
        active = focus.get("active")
        project = bridge.store.session(active["id"]).get("project") if active else None
        return {"focus": focus, "project": project or ((active or {}).get("task") or {}).get("project")}
    if command == "tasks":
        return {"tasks": bridge.tasks()}
    if command == "projects":
        return {"projects": [item["name"] for item in report.projects()]}
    if command == "start":
        return bridge.start(args.minutes, args.objective, args.kind, args.task, args.project, origin="t3")
    if command in ("pause", "resume", "finish"):
        return bridge.control(command)
    if command == "closings":
        return {"closings": bridge.closings()}
    if command == "close-info":
        value = report.close_info(bridge.deep_work, bridge.store, args.session)
        if not value.get("ok"):
            raise BridgeError(value.get("error", "failed"), "No se pudo leer la sesión en Deep Work.")
        return value
    if command == "close":
        return {"close": bridge.launch_close(args.session)}
    if command == "auto-close":
        # Deep Work's trigger: a short process that also watches the closing's first minute and a half.
        return {"close": bridge.auto_close(args.session, watch=90)}
    if command == "complete-close":
        if args.check:
            return {"check": bridge.complete(args.session, read_json(args.result), check=True)}
        return {"session": bridge.complete(args.session, read_json(args.result))}
    if command == "skip-close":
        return {"session": bridge.skip(args.session)}
    if command == "set-project":
        return {"session": bridge.set_project(args.session, args.project)}
    if command == "activity":
        return {"activity": activity.window(args.start, args.end)}
    if command == "week":
        value = report.week(bridge.deep_work, bridge.store, args.date)
        if not value.get("ok"):
            raise BridgeError(value.get("error", "failed"), "Deep Work no devolvió las sesiones.")
        if args.markdown:
            sys.stdout.write(report.markdown(value) + "\n")
            return None
        return {"week": value}
    if command == "pair":
        link = args.link or os.environ.get("DEEP_WORK_T3_PAIRING") or sys.stdin.readline()
        return {"t3": bridge.pair(link)}
    if command == "unpair":
        return {"t3": bridge.unpair()}
    if command == "settings":
        values = {}
        if args.auto_close:
            values["autoClose"] = args.auto_close == "on"
        if args.min_minutes is not None:
            values["minCloseMinutes"] = args.min_minutes
        if args.close_project:
            values["closeProjectPath"] = args.close_project
        return {"settings": bridge.settings(values)}
    raise BridgeError("unknown", "Orden desconocida.")


if __name__ == "__main__":
    sys.exit(main())
