"""Opt-in EventKit integration check. Running this command authorizes its temporary event."""
import datetime
import json
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
run = root / 'verification/runtime' / (datetime.datetime.now().strftime('%Y%m%d-%H%M%S') + '-calendar-live')
run.mkdir(parents=True)
source = Path.home() / 'Library/Application Support/Deep Work/state.json'
settings = json.loads(source.read_text()).get('settings', {}) if source.exists() else {}
# Copy only the selected calendar identifier. Never load or backfill the real history.
(run / 'state.json').write_text(json.dumps({'version': 1, 'sessions': [], 'active': None, 'settings': {
    'sound': 'silent', 'calendarEnabled': False, 'calendarID': settings.get('calendarID', '')}}))
import os
# DEEPWORK_APP selects a bundle; defaults to the build. Use the installed app while build/ is being edited.
app = Path(os.environ.get('DEEPWORK_APP', root / 'build/Deep Work.app'))
print('Prueba autorizada: pedirá acceso completo si falta, creará un evento de 1 minuto y lo borrará.', flush=True)
print('Evidencias y registro de limpieza:', run, flush=True)
with (run / 'run.log').open('w') as log:
    # Launch through LaunchServices so macOS attributes the Calendar permission to Deep Work,
    # not to the terminal that runs this script (a terminal child is denied without a prompt).
    result = subprocess.run(['open', '-n', '-g', '-W', '--stdout', str(run / 'app.out'), '--stderr', str(run / 'app.err'),
                             '-a', str(app), '--args', '--calendar-live-test', str(root / 'verification/calendar-live.js'), str(run)], stdout=log, stderr=log)
report_path = run / 'calendar-live.json'
if report_path.exists():
    report = json.loads(report_path.read_text())
    print(json.dumps(report, ensure_ascii=False, indent=2))
    assert report['calendarBackend'] == 'EventKit'
    assert report['verification']['becameActive'] is False
else:
    print('Sin informe. Si se interrumpió tras crear el evento, el registro state.json conserva la sesión para limpiarlo.')
raise SystemExit(0 if report_path.exists() and json.loads(report_path.read_text()).get('passed') else 1)
