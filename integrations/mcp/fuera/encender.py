"""Puts the phone's door in place, or takes it away. Only when Ángel asks for it: it opens one address to the internet and leaves three things installed.

    python3 integrations/mcp/fuera/encender.py [--quitar | --ver]

On the server: the code, its keys, a user service and two addresses (/mcp public, the bridge's only inside the private network). On the Mac: the bridge's
settings, a launchd agent that starts with Deep Work, and another that opens Deep Work at login: closed, what the phone notes would wait. Run again, it updates the code and keeps the keys and the queue. Taking it away keeps the queue.
"""
import io
import json
import os
from pathlib import Path
import plistlib
import secrets
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[2]
HOST = os.environ.get("DEEP_WORK_HOST", "hp-servidor")
MAC = Path.home() / "Library/Application Support/Deep Work Puerta"
LABEL = "local.angel.deepwork.puente"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
DEEP_WORK = Path.home() / "Applications/Deep Work.app"
APP = DEEP_WORK / "Contents/Resources/mcp/fuera/puente.py"
LOGIN = "local.angel.deepwork.al-iniciar"
LOGIN_PLIST = PLIST.with_name(LOGIN + ".plist")
FILES = ["mcp/server.py", "mcp/tools.py", "mcp/fuera/puerta.py", "t3/dwt3/__init__.py", "t3/dwt3/control.py"]
UNIT = """[Unit]
Description=Deep Work: la puerta de Claude en el movil

[Service]
ExecStart=/usr/bin/python3 -B %h/.local/share/deep-work-puerta/codigo/mcp/fuera/puerta.py
Restart=always
RestartSec=3
MemoryMax=200M
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=read-only
ReadWritePaths=%h/.local/share/deep-work-puerta
PrivateTmp=yes

[Install]
WantedBy=default.target
"""
ON = """set -e
umask 077
d=~/.local/share/deep-work-puerta
mkdir -p $d ~/.config/systemd/user
rm -rf $d/nuevo && mkdir $d/nuevo && tar -xf - -C $d/nuevo
if [ -f $d/claves.json ]; then rm $d/nuevo/claves.json; else mv $d/nuevo/claves.json $d/claves.json; fi
mv $d/nuevo/unidad ~/.config/systemd/user/deep-work-puerta.service
rm -rf $d/codigo && mv $d/nuevo $d/codigo
systemctl --user daemon-reload
systemctl --user enable -q deep-work-puerta
systemctl --user restart deep-work-puerta
tailscale serve --bg --http=8791 http://127.0.0.1:8791 >/dev/null
tailscale funnel --bg --https=443 --set-path=/mcp http://127.0.0.1:8790/mcp >/dev/null
sleep 1
systemctl --user is-active -q deep-work-puerta
cat $d/claves.json
"""
OFF = """tailscale funnel --https=443 --set-path=/mcp off
tailscale serve --http=8791 off
systemctl --user disable -q --now deep-work-puerta
rm -f ~/.config/systemd/user/deep-work-puerta.service
systemctl --user daemon-reload
rm -rf ~/.local/share/deep-work-puerta/codigo
"""
SEE = """systemctl --user is-active deep-work-puerta; tailscale funnel status"""


def far(script, data=b""):
    return subprocess.run(["ssh", "-o", "ConnectTimeout=10", HOST, script], input=data, stdout=subprocess.PIPE, check=True).stdout


def launchd(*words):
    return subprocess.run(["launchctl", *words], capture_output=True).returncode


def at_login():
    """Hidden and in the background, once per login: if Ángel quits it, it stays closed. Already open (macOS reopens apps), it is left alone."""
    return {"Label": LOGIN, "RunAtLoad": True, "ProgramArguments": ["/bin/sh", "-c", 'pgrep -xq DeepWork || exec open -gj "$0"', str(DEEP_WORK)]}


def bundle():
    packed = io.BytesIO()
    keys = {"claude": secrets.token_urlsafe(32), "puente": secrets.token_urlsafe(32)}
    with tarfile.open(fileobj=packed, mode="w") as tar:
        for name, data in [(name, (ROOT / name).read_bytes()) for name in FILES] + [("claves.json", json.dumps(keys).encode()), ("unidad", UNIT.encode())]:
            entry = tarfile.TarInfo(name)
            entry.size, entry.mode = len(data), 0o600
            tar.addfile(entry, io.BytesIO(data))
    return packed.getvalue()


def main():
    domain = "gui/%d" % os.getuid()
    if "--ver" in sys.argv:
        print(far(SEE).decode())
        for what, label in (("puente", LABEL), ("abrir al iniciar sesión", LOGIN)):
            print("Mac, %s: %s" % (what, "puesto" if launchd("print", domain + "/" + label) == 0 else "sin poner"))
        return
    launchd("bootout", domain + "/" + LABEL)
    launchd("bootout", domain + "/" + LOGIN)
    if "--quitar" in sys.argv:
        PLIST.unlink(missing_ok=True)
        LOGIN_PLIST.unlink(missing_ok=True)
        far(OFF)
        return print("Quitado. La cola y las claves siguen en el servidor, en ~/.local/share/deep-work-puerta.")
    if not APP.exists():
        sys.exit("La versión instalada de Deep Work no lleva el puente. Instala antes una que lo lleve.")
    keys = json.loads(far(ON, bundle()))
    name = json.loads(far("tailscale status --json --peers=false"))["Self"]["DNSName"].rstrip(".")
    MAC.mkdir(mode=0o700, parents=True, exist_ok=True)
    settings = MAC / "puente.json"
    with open(os.open(settings, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as stream:
        json.dump({"url": "http://%s:8791" % name, "clave": keys["puente"]}, stream)
    PLIST.write_bytes(plistlib.dumps({
        "Label": LABEL, "ProgramArguments": ["/usr/bin/python3", "-B", "-E", "-S", str(APP)], "RunAtLoad": True, "ProcessType": "Background",
        "WatchPaths": [str(Path.home() / "Library/Application Support/Deep Work Control/endpoint.json")], "KeepAlive": {"SuccessfulExit": False}, "ThrottleInterval": 10,
        "StandardErrorPath": str(MAC / "puente.log")}))
    LOGIN_PLIST.write_bytes(plistlib.dumps(at_login()))
    if launchd("bootstrap", domain, str(PLIST)) or launchd("bootstrap", domain, str(LOGIN_PLIST)):
        sys.exit("launchd no ha aceptado el puente o la apertura al iniciar sesión")
    print("Encendida. Dirección para Claude: https://%s/mcp\nSu clave está en el servidor, en ~/.local/share/deep-work-puerta/claves.json («claude»)." % name)


if __name__ == "__main__":
    main()
