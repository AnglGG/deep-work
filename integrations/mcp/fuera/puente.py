"""The Mac's end of `puerta.py`: while Deep Work is open, asks the server for what Ángel told Claude on the phone and gives it to the app.

It calls out and listens to nothing. launchd starts it when the app opens (its control folder changes) and it ends with the app: nothing stays behind.
Runs with the Python 3.9 of macOS, without dependencies.
"""
import fcntl
import json
import os
from pathlib import Path
import sys
import time
import urllib.error
import urllib.request

HERE = Path(os.path.realpath(__file__)).parent
sys.path[:0] = [str(HERE.parents[1] / "t3")]
from dwt3 import control  # noqa: E402

FOLDER = Path(os.environ.get("DEEP_WORK_PUENTE") or Path.home() / "Library/Application Support/Deep Work Puerta")
DIRECTORY = Path(os.environ.get("DEEP_WORK_CONTROL") or control.DEFAULT_DIRECTORY)
NOT_NOW = {"arrancando", "ocupado", "no_organizer", "unauthorized"}  # The app touched nothing: it is asked again later.
FRESH = 300


class Journal:
    """What was given to the app, on disk before and after: an answer lost on its way to the server is not a second task."""

    def __init__(self, path):
        self.path = path
        try:
            self.rows = json.loads(path.read_text())
        except (OSError, ValueError):
            self.rows = {}

    def __getitem__(self, order):
        return self.rows.get(str(order))

    def __setitem__(self, order, value):
        self.rows[str(order)] = value
        for old in sorted(self.rows, key=int)[:-500]:
            del self.rows[old]
        partial = self.path.with_suffix(".partial")
        with open(partial, "w") as stream:
            json.dump(self.rows, stream, ensure_ascii=False)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(partial, self.path)


class Bridge:
    def __init__(self, url, key, journal, directory=DIRECTORY, patience=60.0):
        self.url, self.key, self.journal, self.directory, self.patience = url.rstrip("/"), key, journal, directory, patience

    def post(self, path, body, timeout=40.0):
        request = urllib.request.Request(self.url + path, json.dumps(body).encode(), {"Authorization": "Bearer " + self.key, "Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=timeout) as answer:
            return json.loads(answer.read())

    def ask(self, operation, args):
        """ok with its value, later (nothing was touched), error with its code, or doubt: it may be done."""
        try:
            answer = control.request({"operation": operation, "assistant": args}, self.directory, self.patience)
        except control.ControlTimeout:
            return {"doubt": True, "error": "Deep Work no contestó a tiempo y puede haberse hecho: míralo en el día."}
        except (control.ControlError, OSError, ValueError):
            return {"later": True}
        if answer.get("ok"):
            return {"ok": True, "value": answer.get("assistant")}
        code, said = answer.get("error", "failed"), answer.get("assistant")
        if code in NOT_NOW:
            return {"later": True}
        if code == "failed":
            return {"doubt": True, "error": "Deep Work tuvo un error y puede haberse hecho: míralo en el día."}
        return {"code": code, "error": said if isinstance(said, str) else "La versión de Deep Work del Mac es anterior a esto."}

    def noted(self, title):
        """The open task with that very title, if the app has it."""
        found = self.ask("assistant_search", {"texto": title[:200]})
        rows = (found.get("value") or {}).get("tareas", []) if found.get("ok") else []
        return next((row for row in rows if row.get("titulo") == title and not row.get("hecha")), None)

    def note(self, args, rescue, doubt):
        """A note is never lost: if it was promised and no longer fits, it goes in with what still does, and it is said."""
        args, lost = dict(args), []
        for _ in range(5):
            if doubt:
                there = self.noted(args["titulo"])
                if there:
                    return {"ok": True, "value": {"apuntado": args["titulo"], "tarea": there.get("tarea"), "repetido": True}}
            answer = self.ask("assistant_note", args)
            if answer.get("doubt") and not doubt:
                doubt = True
                time.sleep(min(3, self.patience))
                continue
            code = answer.get("code")
            if not rescue or code is None:
                break
            if code == "hora_pasada" and args.pop("hora", None):
                args.pop("duracion_min", None)
                lost.append("la hora ya había pasado y quedó en la lista de ese día, sin hora")
            elif code == "dia_pasado":
                lost.append("era para el %s, que ya había pasado: quedó para hoy" % args.get("fecha"))
                args["fecha"] = "hoy"
                args.pop("hora", None), args.pop("duracion_min", None)
            elif code == "proyecto_desconocido" and args.pop("proyecto", None):
                lost.append("ese proyecto no existe y quedó sin proyecto")
            else:
                break
        if answer.get("ok") and not answer["value"].get("tarea") and not args.get("hora"):
            # Said twice, the app does not say which one it is, and what he adds next needs it.
            answer["value"] = dict(answer["value"], tarea=(self.noted(args["titulo"]) or {}).get("tarea"))
        if answer.get("ok") and lost:
            answer["value"] = dict(answer["value"], arreglo="Apuntado al encenderse el Mac, pero " + "; ".join(lost) + ".")
        return answer

    def run(self, order):
        """Does one order, once. The answer is what `/hecho` takes."""
        known = self.journal[order["id"]]
        if known and known.get("answer") and not order["rescue"]:
            return known["answer"]
        doubt = bool(known) and not known.get("answer")
        self.journal[order["id"]] = {"at": time.time()}
        if order["tool"] == "apuntar":
            answer = self.note(order["args"], order["rescue"], doubt)
        elif order["tool"] == "completar" and doubt:
            # Done twice, one that repeats would skip a date.
            answer = {"error": "No se sabe si se completó: el Mac se durmió a mitad. Míralo en el día."}
        else:
            answer = self.ask(order["operation"], order["args"])
        answer = {key: answer[key] for key in ("ok", "value", "later", "error") if key in answer}
        if answer.get("later"):
            if not doubt:
                self.journal.rows.pop(str(order["id"]), None)
        else:
            self.journal[order["id"]] = {"at": time.time(), "answer": answer}
        return answer

    def photo(self):
        days = {}
        for day in ("hoy", "mañana"):
            read = self.ask("assistant_day", {"dia": day})
            if not read.get("ok"):
                return False
            days[read["value"]["dia"]] = read["value"]
        self.post("/foto", {"dias": days})
        return True

    def step(self, wait=25.0):
        order = self.post("/coger", {"espera": wait}, wait + 15)["orden"]
        if order is None:
            return None
        answer = self.run(order)
        self.post("/hecho", {"id": order["id"], "respuesta": answer})
        return order["tool"], answer


def pid(directory=DIRECTORY):
    """The open app's, or None."""
    try:
        found = int(json.loads((directory / "endpoint.json").read_text())["pid"])
        os.kill(found, 0)
        return found
    except (OSError, ValueError, KeyError):
        return None


def main():
    os.umask(0o077)
    settings = json.loads((FOLDER / "puente.json").read_text())
    lock = open(FOLDER / "puente.lock", "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return
    link, pictured, pause = Bridge(settings["url"], settings["clave"], Journal(FOLDER / "hecho.json")), 0.0, 1.0
    while pid():
        try:
            if time.time() - pictured > FRESH and link.photo():
                pictured = time.time()
            done = link.step()
            pause = 1.0
            if done and done[1].get("later"):
                time.sleep(3)
            elif done and done[0] not in ("ver_dia", "buscar", "organizar"):
                pictured = 0.0
        except (OSError, ValueError) as error:  # No network, or the server is away: it waits, a little more each time.
            print("puente: %s" % type(error).__name__, file=sys.stderr, flush=True)
            time.sleep(pause)
            pause = min(pause * 2, 60)


if __name__ == "__main__":
    main()
