"""Network opt-in with isolated state, no installed app, input, browser or system volume."""
import datetime,json,subprocess
from pathlib import Path
root=Path(__file__).resolve().parents[1]
run=root/'verification/runtime'/datetime.datetime.now().strftime('%Y%m%d-%H%M%S-youtube-shuffle')
run.mkdir(parents=True)
with (run/'live.log').open('w') as log:
    result=subprocess.run([str(root/'build/Deep Work.app/Contents/MacOS/DeepWork'),'--youtube-live-test',str(root/'verification/youtube-live.js'),str(run)],stdout=log,stderr=log,timeout=190)
report=json.loads((run/'youtube-live.json').read_text())
assert report['verification']['becameActive'] is False
print(json.dumps({'directory':str(run),'exitCode':result.returncode,'passed':report['passed'],'sessions':[{k:v for k,v in session.items() if k not in ('samples','withinTwenty')} for session in report.get('sessions',[])],'error':report.get('error'),'verification':report['verification']},indent=2))
raise SystemExit(result.returncode)
