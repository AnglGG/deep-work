"""The door for the phone, end to end: Claude's HTTP requests, the server's queue on disk, the Mac's bridge and a fake app on the real control channel."""
import datetime
import http.client
import json
import os
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest

HERE = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(HERE), str(HERE / "fuera"), str(HERE / "tests")]
import puente  # noqa: E402
import puerta  # noqa: E402
from test_server import FakeApp  # noqa: E402

CLAUDE, BRIDGE = "c" * 43, "p" * 43
META = {"io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {}}


class App:
    """A list of tasks behind the channel, with the app's own words for what matters here."""

    def __init__(self):
        self.tasks, self.requests, self.refuse, self.lose = {}, [], {}, 0

    def __call__(self, body):
        operation, args = body["operation"], body["assistant"]
        self.requests.append((operation, args))
        if operation == "assistant_day":
            day = str(puerta.today() + datetime.timedelta(days=1 if args.get("dia") == "mañana" else 0))
            return {"ok": True, "assistant": {"dia": day, "revision": "r", "es_hoy": True, "tareas": [{"titulo": t["titulo"]} for t in self.tasks.values()]}}
        if operation == "assistant_search":
            return {"ok": True, "assistant": {"tareas": [{"tarea": key, "titulo": t["titulo"], "notas": "secreto"} for key, t in self.tasks.items() if args["texto"] in t["titulo"]]}}
        if operation == "assistant_note":
            for field, code in self.refuse.items():
                if args.get(field) not in (None, "hoy"):
                    return {"ok": False, "error": code, "assistant": "No: " + code}
            key = "T%d" % (len(self.tasks) + 1)
            self.tasks[key] = dict(args)
            if self.lose:
                self.lose -= 1
                return {"ok": False, "error": "failed"}
            return {"ok": True, "assistant": {"apuntado": args["titulo"], "tarea": key, "cambio": "u" + key}}
        if operation == "assistant_undo":
            return {"ok": True, "assistant": {"deshecho": self.tasks.pop(args["cambio"][1:])["titulo"]}}
        if args.get("tarea") not in self.tasks and not set(args.get("tareas", [])) <= set(self.tasks) or not (args.get("tarea") or args.get("tareas")):
            return {"ok": False, "error": "tarea_desconocida", "assistant": "No existe esa tarea."}
        if operation == "assistant_change":
            self.tasks[args["tarea"]].update({k: v for k, v in args.items() if k != "tarea"})
        else:
            for key in args["tareas"]:
                self.tasks[key]["hecha"] = True
        return {"ok": True, "assistant": {"cambio": "x"}}


class DoorTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.app = Path(folder.name), App()
        self.start()
        self.channel = self.folder / "control"
        self.channel.mkdir(mode=0o700)

    def start(self):
        self.store, self.front, self.back = puerta.serve(self.folder / "puerta", 0, 0, {"claude": CLAUDE, "puente": BRIDGE}, poll=0.01, patience=5.0, reading=5.0)
        self.addCleanup(self.store.db.close)
        for server in (self.front, self.back):
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)
        self.url = "http://127.0.0.1:%d" % self.back.server_address[1]
        self.link = puente.Bridge(self.url, BRIDGE, puente.Journal(self.folder / "hecho.json"), self.folder / "control", 0.4)

    def post(self, body, port=None, path="/mcp", key=CLAUDE, **headers):
        link = http.client.HTTPConnection("127.0.0.1", port or self.front.server_address[1], timeout=20)
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        link.request("POST", path, data, dict({"Authorization": "Bearer " + key, "Accept": "application/json, text/event-stream"}, **{k.replace("_", "-"): v for k, v in headers.items()}))
        answer = link.getresponse()
        raw = answer.read()
        link.close()
        return answer.status, json.loads(raw) if raw else None

    def rpc(self, method, params=None, **headers):
        sent = dict({"MCP-Protocol-Version": "2026-07-28", "Mcp-Method": method}, **headers)
        return self.post({"jsonrpc": "2.0", "id": 1, "method": method, "params": dict(params or {}, _meta=META)}, **sent)

    def tool(self, name, **args):
        status, body = self.rpc("tools/call", {"name": "deepwork_" + name, "arguments": args}, **{"Mcp-Name": "deepwork_" + name})
        self.assertEqual(status, 200, body)
        said = body["result"]["content"][0]["text"]
        return body["result"]["isError"], json.loads(said) if said.startswith("{") else said

    def open_app(self):
        fake = FakeApp(self.channel, self.app)
        self.addCleanup(fake.stop)
        return fake

    def awake(self):
        """The Mac with the app open and its bridge asking."""
        self.open_app()
        running = [True]

        def loop():
            while running[0]:
                self.link.step(0.2)
        thread = threading.Thread(target=loop)
        thread.start()
        self.addCleanup(lambda: (running.clear(), running.append(False), thread.join()))
        while not self.store.present():
            time.sleep(0.005)

    def drain(self):
        while self.link.step(0):
            pass
        self.store.seen = 0  # Asleep again, without waiting for the server to notice.

    def titles(self):
        return sorted(task["titulo"] for task in self.app.tasks.values())

    # Who gets in, and how it speaks.

    def test_without_the_key_nothing_is_read_and_the_bridge_is_not_at_the_public_door(self):
        for key in ("", "x", BRIDGE):
            self.assertEqual(self.post({}, key=key)[0], 401)
        for path in ("/coger", "/hecho", "/foto", "/"):
            self.assertEqual(self.post({}, path=path)[0], 404)
        self.assertEqual(self.post({}, port=self.back.server_address[1], path="/coger", key=CLAUDE)[0], 401)
        self.assertEqual(self.post({}, Origin="https://malo.example")[0], 403)
        self.assertEqual(self.post(b"x" * (puerta.LIMIT + 1))[0], 413)
        self.assertEqual([self.post(body)[0] for body in (b"{no", b"null", b"[]", b"3")], [400] * 4)

    def test_only_the_new_revision(self):
        status, body = self.post({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}})
        self.assertEqual((status, body["error"]["code"], body["error"]["data"]), (400, -32022, {"supported": ["2026-07-28"], "requested": "2025-11-25"}))
        link = http.client.HTTPConnection("127.0.0.1", self.front.server_address[1], timeout=5)
        link.request("GET", "/mcp")
        self.assertEqual(link.getresponse().status, 405)
        link.close()
        self.assertIn("Apuntado. ¿Para cuándo", self.rpc("server/discover")[1]["result"]["instructions"])
        tools = self.rpc("tools/list")[1]["result"]["tools"]
        self.assertEqual([t["name"] for t in tools], ["deepwork_" + n for n in puerta.OFFERED])
        self.assertNotIn("texto", tools[1]["inputSchema"]["properties"])
        self.assertEqual(self.rpc("resources/list")[0], 404)
        self.assertEqual(self.rpc("tools/list", **{"Mcp-Method": "tools/call"})[1]["error"]["code"], -32020)
        self.assertEqual(self.rpc("tools/call", {"name": "borrar"}, **{"Mcp-Name": "borrar"})[1]["error"]["code"], -32602)

    # With the Mac awake.

    def test_awake_it_is_in_the_app_before_he_is_told(self):
        self.awake()
        failed, noted = self.tool("apuntar", titulo="Llamar a Marta")
        self.assertEqual((failed, noted["tarea"], self.titles()), (False, "T1", ["Llamar a Marta"]))
        self.assertNotIn("pendiente", noted)
        self.tool("cambiar", tarea="T1", prioridad=1, fecha="mañana")
        self.assertEqual((self.app.tasks["T1"]["prioridad"], self.app.tasks["T1"]["fecha"]), (1, str(puerta.today() + datetime.timedelta(days=1))))
        self.assertNotIn("secreto", json.dumps(self.tool("buscar", texto="Marta")))
        self.assertEqual(self.tool("ver_dia")[1]["revision"], "r")
        self.assertEqual(self.tool("deshacer", cambio=noted["cambio"]), (False, {"deshecho": "Llamar a Marta"}))

    def test_awake_what_the_app_refuses_is_said_at_once_and_not_written(self):
        self.awake()
        self.app.refuse = {"proyecto": "proyecto_desconocido"}
        self.assertEqual(self.tool("apuntar", titulo="X", proyecto="Nada"), (True, "No: proyecto_desconocido"))
        self.assertEqual((self.titles(), self.store.queued()), ([], []))

    # With the Mac asleep.

    def test_asleep_it_is_kept_even_if_the_server_restarts_and_goes_in_once(self):
        failed, noted = self.tool("apuntar", titulo="Comprar pilas", fecha="mañana")
        self.assertFalse(failed)
        self.assertIn("Guardado", noted["pendiente"])
        self.tool("apuntar", titulo="Comprar pilas", fecha="mañana")  # Claude, again.
        self.start()
        self.assertEqual(len(self.store.queued()), 1)
        self.open_app()
        self.drain()
        self.assertEqual([(t["titulo"], t["fecha"]) for t in self.app.tasks.values()], [("Comprar pilas", str(puerta.today() + datetime.timedelta(days=1)))])
        self.assertEqual(self.store.queued(), [])

    def test_asleep_what_he_adds_afterwards_corrects_the_same_note(self):
        noted = self.tool("apuntar", titulo="Llamar al gestor")[1]
        changed = self.tool("cambiar", tarea=noted["tarea"], fecha="mañana", hora="17:00", prioridad=1)[1]
        self.assertEqual((changed["hora"], changed["prioridad"]), ("17:00", 1))
        gone = self.tool("apuntar", titulo="Una tontería")[1]
        self.assertTrue(self.tool("deshacer", cambio=gone["cambio"])[1]["deshecho"])
        self.open_app()
        self.drain()
        self.assertEqual([(t["titulo"], t["hora"], t["prioridad"]) for t in self.app.tasks.values()], [("Llamar al gestor", "17:00", 1)])
        # It already left: the same value still names it.
        self.tool("cambiar", tarea=noted["tarea"], prioridad=2)
        self.tool("completar", tareas=[noted["tarea"]])
        self.drain()
        self.assertEqual((self.app.tasks["T1"]["prioridad"], self.app.tasks["T1"]["hecha"]), (2, True))

    def test_asleep_a_note_whose_hour_or_day_went_by_is_not_lost_and_it_is_said(self):
        self.tool("apuntar", titulo="Dentista", fecha="hoy", hora="23:59", proyecto="Nada")
        self.app.refuse = {"hora": "hora_pasada", "fecha": "dia_pasado", "proyecto": "proyecto_desconocido"}
        self.open_app()
        self.drain()
        self.assertEqual(self.app.tasks["T1"], {"titulo": "Dentista", "fecha": "hoy"})
        news = self.tool("ver_dia")[1]["de_antes"]
        self.assertEqual((len(news), news[0]["titulo"]), (1, "Dentista"))
        for word in ("la hora", "quedó para hoy", "sin proyecto"):
            self.assertIn(word, news[0]["paso"])
        self.assertNotIn("de_antes", self.tool("ver_dia")[1])

    def test_asleep_the_day_is_the_last_copy_and_says_so_and_a_plan_waits_for_nobody(self):
        self.assertIn("no se sabe", self.tool("ver_dia")[1]["problemas"][0])
        self.open_app()
        self.app.tasks["T1"] = {"titulo": "Informe"}
        self.assertTrue(self.link.photo())
        self.store.seen = 0
        self.tool("apuntar", titulo="Pan")
        failed, day = self.tool("ver_dia")
        self.assertEqual((failed, day["tareas"], day["en_cola"][0]["titulo"]), (False, [{"titulo": "Informe"}], "Pan"))
        self.assertIn("copia_de", day)
        self.assertNotIn("revision", day)
        failed, said = self.tool("bloque_en_marcha", accion="terminar")
        self.assertTrue(failed and "No se ha cambiado nada" in said)
        self.drain()
        self.assertNotIn("assistant_work", [operation for operation, _ in self.app.requests])

    # What goes wrong on the way.

    def test_the_app_closed_or_starting_leaves_it_in_the_queue(self):
        self.tool("apuntar", titulo="Pan")
        self.assertTrue(self.link.step(0)[1]["later"])
        self.assertEqual(len(self.store.queued()), 1)
        self.open_app()
        self.drain()
        self.assertEqual(self.titles(), ["Pan"])

    def test_an_answer_lost_on_the_way_never_makes_two(self):
        self.open_app()
        self.tool("apuntar", titulo="Pan")
        order = self.link.post("/coger", {"espera": 0})["orden"]
        self.store.seen = 0
        self.link.run(order)  # Done, and the Mac goes to sleep before saying it.
        self.store.db.execute("UPDATE orden SET taken=0")
        self.link = puente.Bridge(self.url, BRIDGE, puente.Journal(self.folder / "hecho.json"), self.channel, 0.4)
        self.drain()
        self.assertEqual((self.titles(), self.store.queued()), (["Pan"], []))
        # Written, but the app failed while answering: it looks before asking again.
        self.app.lose = 1
        self.tool("apuntar", titulo="Leche")
        self.drain()
        self.assertEqual(self.titles(), ["Leche", "Pan"])
        # The bridge died in the middle of it.
        self.tool("apuntar", titulo="Huevos")
        order = self.link.post("/coger", {"espera": 0})["orden"]
        self.store.seen = 0
        self.link.journal[order["id"]] = {"at": 0}
        self.app({"operation": "assistant_note", "assistant": order["args"]})
        self.store.db.execute("UPDATE orden SET taken=0 WHERE state='taken'")
        self.drain()
        self.assertEqual(self.titles(), ["Huevos", "Leche", "Pan"])

    def test_a_date_that_is_not_one_is_said_before_keeping_it(self):
        for args in ({"fecha": "el jueves"}, {"fecha": "2020-01-01"}, {"hora": "25:00"}, {"prioridad": 9}, {"texto": "x"}):
            failed, said = self.tool("apuntar", titulo="Pan", **args)
            self.assertTrue(failed, args)
            self.assertIn("No se ha cambiado nada", said)
        self.assertTrue(self.tool("apuntar", titulo=" ")[0])
        self.assertEqual(self.store.queued(), [])


if __name__ == "__main__":
    unittest.main()
