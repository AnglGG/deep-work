"""One conversation of a real Claude with the phone's door over HTTP, against the test app and its fakes: never the installed app, its data or its accounts.

    python3 integrations/mcp/tests/rehearse_fuera.py BINARY despierto|dormido "apúntame llamar a Marta" "mañana, y es urgente" …

BINARY is the swift-desktop checks executable. Asleep, the Mac's bridge starts only when the conversation is over. It spends Claude usage: no suite runs it.
"""
import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
import uuid

HERE = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(HERE), str(HERE / "fuera"), str(HERE / "tests")]
import puente  # noqa: E402
import puerta  # noqa: E402
from rehearse import TODAY  # noqa: E402

puerta.today = lambda: datetime.date(2026, 10, 24)  # The fakes live on that day.
VOICE = TODAY + " Ángel te habla por voz desde el móvil: tu respuesta se lee en alto."


def say(text, folder, port, session, first):
    config = {"mcpServers": {"deep-work": {"type": "http", "url": "http://127.0.0.1:%d/mcp" % port, "headers": {"Authorization": "Bearer " + "c" * 43}}}}
    done = subprocess.run(["claude", "-p", text, "--mcp-config", json.dumps(config), "--strict-mcp-config", "--setting-sources", "", "--tools", "", "--allowedTools", "mcp__deep-work",
                           "--session-id" if first else "--resume", session, "--append-system-prompt", VOICE, "--output-format", "stream-json", "--verbose",
                           "--model", os.environ.get("REHEARSE_MODEL", "sonnet")], cwd=folder, text=True, capture_output=True, timeout=150)
    print("\n— " + text)
    for line in done.stdout.splitlines():
        event = json.loads(line)
        content = event.get("message", {}).get("content", []) if isinstance(event.get("message"), dict) else []
        for part in content if isinstance(content, list) else []:
            if part.get("type") == "tool_use":
                print("  → %s %s" % (part["name"].replace("mcp__deep-work__", ""), json.dumps(part["input"], ensure_ascii=False)))
            elif part.get("type") == "tool_result" and part.get("is_error"):
                print("    ✗ %s" % json.dumps(part["content"], ensure_ascii=False)[:300])
            elif part.get("type") == "text" and event["type"] == "assistant":
                print("  " + part["text"])
    if done.returncode:
        print(done.stderr[-800:] + done.stdout[-500:], file=sys.stderr)


def main():
    binary, awake, turns = sys.argv[1], sys.argv[2] == "despierto", sys.argv[3:]
    with tempfile.TemporaryDirectory() as root:
        root = Path(root)
        (root / "work").mkdir()
        app = subprocess.Popen([binary, str(root / "app"), "--assistant-serve"], env={**os.environ, "CHECKS_LIMIT": "1800"})
        try:
            while not (root / "app/control/endpoint.json").exists():
                if app.poll() is not None:
                    sys.exit("The test app did not start")
                time.sleep(0.05)
            store, front, back = puerta.serve(root / "puerta", 0, 0, {"claude": "c" * 43, "puente": "p" * 43})
            link = puente.Bridge("http://127.0.0.1:%d" % back.server_address[1], "p" * 43, puente.Journal(root / "hecho.json"), root / "app/control")
            running = threading.Event()
            link.photo()
            worker = threading.Thread(target=lambda: [link.step(0.3) for _ in iter(running.is_set, True)])
            if awake:
                worker.start()
            session = str(uuid.uuid4())
            for index, text in enumerate(turns):
                say(text, root / "work", front.server_address[1], session, index == 0)
            if awake:
                running.set()
                worker.join()
            else:
                print("\n(se enciende el Mac)")
                while link.step(0):
                    pass
            shown = link.ask("assistant_day", {"dia": "mañana"})["value"]
            print("\n=== Tareas al final")
            for task in shown.get("tareas", []):
                print("  " + json.dumps({k: v for k, v in task.items() if k in ("titulo", "fecha", "prioridad", "en_bloque")}, ensure_ascii=False))
        finally:
            (root / "app/stop").touch()
            app.wait(20)
        print("=== Calendario al final\n" + (root / "app/hours.txt").read_text())


if __name__ == "__main__":
    main()
