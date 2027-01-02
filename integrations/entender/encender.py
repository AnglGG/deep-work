"""Puts who reads what Ángel says on the server, or takes it away. Only when he asks for it: it opens one address to the internet, behind a key.

    python3 integrations/entender/encender.py [--quitar | --ver]

On the server: the code, its key, a user service and the address (/entender). On the Mac: the address and the key, in ~/.config/deep-work/entender.json, that
Deep Work reads when it opens and gives to the iPhone over his own iCloud. Run again, it updates the code and keeps the key.
"""
import json
import os
from pathlib import Path
import secrets
import subprocess
import sys

HERE, HOST = Path(__file__).resolve().parent, os.environ.get("DEEP_WORK_HOST", "hp-servidor")
MAC = Path.home() / ".config/deep-work/entender.json"
UNIT = """[Unit]
Description=Deep Work: entiende lo que dice Angel

[Service]
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=/usr/bin/python3 -B %h/.local/share/deep-work-entender/entender.py
Restart=always
RestartSec=3
MemoryMax=1500M
NoNewPrivileges=yes
ProtectSystem=strict
# Claude and Codex renew their own sign-in in their folders.
ReadWritePaths=%h/.claude %h/.claude.json %h/.codex
PrivateTmp=yes

[Install]
WantedBy=default.target
"""
ON = """set -e
umask 077
d=~/.local/share/deep-work-entender
mkdir -p $d ~/.config/systemd/user
[ -s $d/clave ] || printf %%s '%s' > $d/clave
cat > $d/entender.py
cat > ~/.config/systemd/user/deep-work-entender.service <<'UNIDAD'
%sUNIDAD
systemctl --user daemon-reload
systemctl --user enable -q deep-work-entender
systemctl --user restart deep-work-entender
tailscale funnel --bg --https=443 --set-path=/entender http://127.0.0.1:8792/ >/dev/null
sleep 1
systemctl --user is-active -q deep-work-entender
cat $d/clave
"""
OFF = """tailscale funnel --https=443 --set-path=/entender off
systemctl --user disable -q --now deep-work-entender
rm -f ~/.config/systemd/user/deep-work-entender.service
systemctl --user daemon-reload
rm -rf ~/.local/share/deep-work-entender
"""


def far(script, data=b""):
    return subprocess.run(["ssh", "-o", "ConnectTimeout=10", HOST, script], input=data, stdout=subprocess.PIPE, check=True).stdout


def main():
    if "--ver" in sys.argv:
        return print(far("systemctl --user is-active deep-work-entender; tailscale funnel status").decode(), "Mac:", "puesto" if MAC.exists() else "sin poner")
    if "--quitar" in sys.argv:
        far(OFF)
        MAC.unlink(missing_ok=True)
        return print("Quitado. Lo que se diga entero se queda como se dijo.")
    key = far(ON % (secrets.token_urlsafe(32), UNIT), (HERE / "entender.py").read_bytes()).decode().strip()
    name = json.loads(far("tailscale status --json --peers=false"))["Self"]["DNSName"].rstrip(".")
    MAC.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with open(os.open(MAC, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as stream:
        json.dump({"url": "https://%s/entender" % name, "clave": key}, stream)
    print("Encendido en https://%s/entender. Deep Work lo usa al abrirse otra vez." % name)


if __name__ == "__main__":
    main()
