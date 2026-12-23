"""A real AI over MCP against the test app and its fakes: never the installed app, its data or its accounts.

    python3 integrations/mcp/tests/rehearse.py BINARY "¿qué tengo hoy?" ["organízame la tarde" …]

BINARY is the swift-desktop checks executable. Each request is a new conversation of Claude Code with this server as its only tool; they share the same
day. Prints the calls it made, what it said, and the day at the end. It spends Claude usage, so no suite runs it.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

# The fakes live on that day.
TODAY = "Hoy es sábado 24 de octubre de 2026 y son las 14:00; ignora cualquier otra fecha del sistema."
SERVER = Path(__file__).resolve().parents[1] / "deep-work-mcp"


def ask(text, folder, channel):
    config = {"mcpServers": {"deep-work": {"command": str(SERVER), "env": {"DEEP_WORK_CONTROL": str(channel)}}}}
    done = subprocess.run(["claude", "-p", text, "--mcp-config", json.dumps(config), "--strict-mcp-config", "--setting-sources", "", "--tools", "",
                           "--allowedTools", "mcp__deep-work", "--no-session-persistence", "--append-system-prompt", TODAY,
                           "--output-format", "stream-json", "--verbose"]
                          + (["--model", os.environ["REHEARSE_MODEL"]] if os.environ.get("REHEARSE_MODEL") else []),
                          cwd=folder, text=True, capture_output=True, timeout=300)
    print("\n=== " + text)
    for line in done.stdout.splitlines():
        event = json.loads(line)
        content = event.get("message", {}).get("content", []) if isinstance(event.get("message"), dict) else []
        for part in content if isinstance(content, list) else []:
            if part.get("type") == "tool_use":
                print("→ %s %s" % (part["name"].replace("mcp__deep-work__", ""), json.dumps(part["input"], ensure_ascii=False)))
            elif part.get("type") == "tool_result" and part.get("is_error"):
                print("  ✗ %s" % json.dumps(part["content"], ensure_ascii=False)[:300])
            elif part.get("type") == "text" and event["type"] == "assistant":
                print(part["text"])
    if done.returncode:
        print(done.stderr[-800:], file=sys.stderr)


def main():
    binary, requests = sys.argv[1], sys.argv[2:]
    with tempfile.TemporaryDirectory() as root:
        folder = Path(root) / "work"
        folder.mkdir()
        app = subprocess.Popen([binary, str(Path(root) / "app"), "--assistant-serve"], env={**os.environ, "CHECKS_LIMIT": "1800"})
        try:
            channel = Path(root) / "app/control"
            while not (channel / "endpoint.json").exists():
                if app.poll() is not None:
                    sys.exit("The test app did not start")
                time.sleep(0.1)
            for text in requests:
                ask(text, folder, channel)
        finally:
            (Path(root) / "app/stop").touch()
            app.wait(20)
        print("\n=== El día al final\n" + (Path(root) / "app/hours.txt").read_text())


if __name__ == "__main__":
    main()
