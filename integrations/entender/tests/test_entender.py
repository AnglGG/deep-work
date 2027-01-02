"""The reader with no model: what it takes of an answer, and who it lets in."""
import json
from http.server import ThreadingHTTPServer
from pathlib import Path
import sys
import threading
import unittest
from urllib import error, request

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import entender  # noqa: E402

GOOD = {"planes": [{"nombre": "Bilbao", "dia": "2027-01-07", "hasta": None}], "citas": [{"titulo": "Cena", "dia": "2027-01-07", "hora": "21:00", "minutos": 120, "plan": "Bilbao"}], "tareas": [{"titulo": "Cómo ir", "dia": None, "plan": "Bilbao"}]}


class Reading(unittest.TestCase):
    def test_what_is_taken_of_an_answer(self):
        self.assertEqual(entender.pieces("Claro:\n```json\n%s\n```" % json.dumps(GOOD)), GOOD)
        odd = {"planes": [{"nombre": "X", "dia": "el 7"}], "citas": [{"titulo": "Médico", "dia": "2027-01-07", "hora": "por la tarde"}], "tareas": [{"titulo": "  Pan \n integral "}]}
        self.assertEqual(entender.pieces(json.dumps(odd)), {"planes": [], "citas": [], "tareas": [{"titulo": "Pan integral", "dia": None, "plan": None}, {"titulo": "Médico", "dia": "2027-01-07", "plan": None}]})
        for bad in ("no", "{}", '{"planes":3}', '{"tareas":["x"]}'):
            with self.assertRaises((ValueError, TypeError, AttributeError)):
                entender.pieces(bad)

    def test_the_second_reads_when_the_first_fails(self):
        def broken(_):
            raise OSError
        self.assertEqual(entender.understand({"texto": "x", "hoy": "hoy", "planes": []}, (broken, lambda _: "no sé", lambda _: json.dumps(GOOD))), GOOD)
        self.assertIsNone(entender.understand({"texto": "x", "hoy": "hoy", "planes": []}, (broken,)))

    def test_his_words_and_plans_are_in_what_is_asked(self):
        text = entender.prompt(entender.asked({"texto": "100 % seguro {voy}", "hoy": "sábado 2027-01-02", "planes": [{"nombre": "Ana", "dia": "2027-01-04", "hasta": "2027-01-06"}, {"nombre": 3}]}))
        self.assertIn("100 % seguro {voy}", text)
        self.assertIn("Ana (2027-01-04 a 2027-01-06)", text)
        for bad in (None, [], {"texto": " ", "hoy": "x"}, {"texto": "x" * 5000, "hoy": "x"}, {"texto": "x"}):
            self.assertIsNone(entender.asked(bad))


class Door(unittest.TestCase):
    KEY = "k" * 43

    def setUp(self):
        self.seen = []
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), entender.handler(self.KEY, lambda question: self.seen.append(question) or (GOOD if question["texto"] != "nada" else None), entender.Day(3)))
        threading.Thread(target=self.server.serve_forever, args=(0.02,), daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def ask(self, body, key=KEY):
        call = request.Request("http://127.0.0.1:%d/" % self.server.server_port, json.dumps(body).encode(), {"Authorization": "Bearer " + key})
        try:
            with request.urlopen(call, timeout=5) as answer:
                return answer.status, json.loads(answer.read())
        except error.HTTPError as problem:
            return problem.code, None

    def test_only_with_the_key_only_what_it_is_for_and_only_so_many(self):
        self.assertEqual(self.ask({"texto": "x", "hoy": "x"}, "otra")[0], 401)
        self.assertEqual(self.ask({"hola": 1})[0], 400)
        self.assertEqual(self.ask({"texto": "x" * 20000, "hoy": "x"})[0], 413)
        self.assertEqual(self.seen, [])
        self.assertEqual(self.ask({"texto": "Bilbao", "hoy": "x"}), (200, GOOD))
        self.assertEqual(self.ask({"texto": "nada", "hoy": "x"})[0], 502)
        self.assertEqual(self.ask({"texto": "Bilbao", "hoy": "x"})[0], 200)
        self.assertEqual(self.ask({"texto": "Bilbao", "hoy": "x"})[0], 429)


if __name__ == "__main__":
    unittest.main()
