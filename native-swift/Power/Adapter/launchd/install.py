#!/usr/bin/env python3
"""Install, check or remove deepwork-power-watcher (the lid-closed dead-man lock).

Installs, for the current user only:
  ~/Library/Application Support/Deep Work/power/deepwork-power-watcher   (copied from the app bundle or a build)
  ~/Library/LaunchAgents/local.angel.deepwork.power-watcher.plist         (socket activation + RunAtLoad recovery)
  /etc/sudoers.d/deepwork-power   (with --sudoers; needs admin; only `pmset -a disablesleep 0|1`)

launchd starts the watcher only when Deep Work connects to the socket, and once at login to force
SleepDisabled=0 if it was left set. Nothing stays resident while no lock is held.
Never run by the build or by tests: it changes the system. Ask Ángel first.
"""
import argparse, os, plistlib, pwd, shutil, subprocess, sys, tempfile
from pathlib import Path

LABEL = 'local.angel.deepwork.power-watcher'
HOME = Path.home()
SUPPORT = HOME / 'Library/Application Support/Deep Work'
BINARY = SUPPORT / 'power/deepwork-power-watcher'
SOCKET = SUPPORT / 'power-watcher.sock'
AGENT = HOME / 'Library/LaunchAgents' / (LABEL + '.plist')
SUDOERS = Path('/etc/sudoers.d/deepwork-power')


def agent_plist(binary=BINARY, socket=SOCKET):
    return {
        'Label': LABEL,
        'ProgramArguments': [str(binary)],
        'Sockets': {'Listener': {'SockPathName': str(socket), 'SockPathMode': 0o600, 'SockFamily': 'Unix', 'SockType': 'stream'}},
        # Login-time recovery: started with no pending connection it forces SleepDisabled=0 and exits.
        'RunAtLoad': True,
        # Not resident: a clean exit (no holders) stays down until the next connection. A watcher that dies
        # badly (SIGKILL, crash) is restarted at once; with no client pending it restores SleepDisabled=0,
        # so a dead watcher can never leave the flag set without an owner.
        'KeepAlive': {'SuccessfulExit': False},
        # A quick re-lock after the watcher exits must not wait launchd's default 10 s.
        'ThrottleInterval': 1,
        # Standard, not Background: when it does wake (to run sudo/pmset after Deep Work died) it must not be throttled.
        'ProcessType': 'Standard',
        'StandardErrorPath': '/dev/null',
        'StandardOutPath': '/dev/null',
    }


def sudoers_rule(user):
    return (f'# Deep Work: lid-closed keep-awake. Only these two exact commands, nothing else.\n'
            f'{user} ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n')


def install(source, sudoers):
    BINARY.parent.mkdir(parents=True, exist_ok=True)
    tmp = BINARY.with_suffix('.new'); shutil.copy2(source, tmp); os.chmod(tmp, 0o755); os.replace(tmp, BINARY)
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    uid = os.getuid()
    subprocess.run(['launchctl', 'bootout', f'gui/{uid}/{LABEL}'], stderr=subprocess.DEVNULL)
    AGENT.write_bytes(plistlib.dumps(agent_plist()))
    if sudoers:
        rule = sudoers_rule(pwd.getpwuid(uid).pw_name)
        with tempfile.NamedTemporaryFile('w', delete=False) as f: f.write(rule)
        try:
            subprocess.run(['/usr/sbin/visudo', '-cf', f.name], check=True)
            subprocess.run(['sudo', 'install', '-m', '0440', '-o', 'root', '-g', 'wheel', f.name, str(SUDOERS)], check=True)
        finally:
            os.unlink(f.name)
    subprocess.run(['launchctl', 'bootstrap', f'gui/{uid}', str(AGENT)], check=True)


def uninstall(sudoers):
    uid = os.getuid()
    subprocess.run(['launchctl', 'bootout', f'gui/{uid}/{LABEL}'], stderr=subprocess.DEVNULL)
    # Never leave the flag set behind: restore it while the sudoers rule still exists.
    restored = subprocess.run(['sudo', '-n', '/usr/bin/pmset', '-a', 'disablesleep', '0']).returncode == 0
    for path in (AGENT, BINARY, SOCKET):
        if path.exists() or path.is_symlink(): path.unlink()
    if sudoers and SUDOERS.exists(): subprocess.run(['sudo', 'rm', '-f', str(SUDOERS)], check=True)
    if not restored: print('Aviso: no se pudo poner SleepDisabled=0; ejecuta sudo pmset -a disablesleep 0', file=sys.stderr)


def status():
    uid = os.getuid()
    loaded = subprocess.run(['launchctl', 'print', f'gui/{uid}/{LABEL}'], capture_output=True).returncode == 0
    print({'agent': AGENT.exists(), 'loaded': loaded, 'binary': BINARY.exists(), 'socket': SOCKET.exists(),
           'sudoers': SUDOERS.exists()})


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('action', choices=['install', 'uninstall', 'status', 'print-plist', 'print-sudoers'])
    p.add_argument('--binary', type=Path, help='watcher built by native_app_build (Contents/MacOS/deepwork-power-watcher)')
    p.add_argument('--sudoers', action='store_true')
    a = p.parse_args()
    if a.action == 'install':
        if not a.binary or not a.binary.is_file(): p.error('install necesita --binary con el vigilante compilado')
        install(a.binary, a.sudoers)
    elif a.action == 'uninstall': uninstall(a.sudoers)
    elif a.action == 'status': status()
    elif a.action == 'print-plist': sys.stdout.write(plistlib.dumps(agent_plist()).decode())
    else: sys.stdout.write(sudoers_rule(pwd.getpwuid(os.getuid()).pw_name))
