# Calendar mode is opt-in and uses no global input, browser or system volume.
import sys
if len(sys.argv)>1 and sys.argv[1]=='calendar':
    import runpy
    from pathlib import Path
    runpy.run_path(str(Path(__file__).with_name('run-calendar-live.py')),run_name='__main__')
    raise SystemExit(0)
# YouTube mode runs in the background, without input automation or system volume changes.
import sys
if len(sys.argv)>1 and sys.argv[1]=='youtube':
    import runpy
    from pathlib import Path
    runpy.run_path(str(Path(__file__).with_name('run-youtube-live.py')),run_name='__main__')
    raise SystemExit(0)
"""One foreground check, authorized by Ángel; always restore pointer and front app."""
import json, subprocess, time, datetime
from pathlib import Path
root=Path(__file__).resolve().parents[1]
run=root/'verification/runtime'/('live-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S'))
run.mkdir(parents=True)
driver=root/'build/mac-input'
def command(*args):return subprocess.check_output([str(driver),*map(str,args)],text=True).strip()
context=json.loads(command('context'))
fixture=app=recording=None
checks=[]
def check(name,condition):
    checks.append({'name':name,'passed':bool(condition)})
    if not condition:raise AssertionError(name)
def capture(name):subprocess.run(['/usr/sbin/screencapture','-x','-R','475,0,520,180',str(run/(name+'.png'))],check=True)
def state():return json.loads((run/'state.json').read_text())
def click(label):
    buttons=json.loads(command('buttons',app.pid))
    (run/'accessibility-buttons.json').write_text(json.dumps(buttons,indent=2))
    matches=[b for b in buttons if label in (b.get('title',''),b.get('description',''),b.get('help','')) and 'x'in b]
    check('Accessible native button: '+label,bool(matches))
    b=matches[0];command('click',b['x'],b['y']);time.sleep(.65)
try:
    fixture=subprocess.Popen([str(root/'build/fullscreen-fixture')],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    time.sleep(3.5)
    check('Fixture entered real macOS fullscreen',command('fullscreen',fixture.pid)=='true')
    with (run/'live.log').open('w') as log:
        app=subprocess.Popen([str(root/'build/Deep Work.app/Contents/MacOS/DeepWork'),'--verify',str(root/'verification/live-notch.js'),str(run),'--live-notch'],stdout=log,stderr=log)
        time.sleep(2)
        command('move',849,16);time.sleep(1);capture('expanded')
        click('Pausar');check('Real pointer click pauses the session',state()['active']['phase']=='paused');capture('paused')
        click('Continuar');check('Real pointer click resumes the session',state()['active']['phase']=='running')
        click('Me he distraído');check('Real pointer click records a distraction',state()['active']['interruptions']==1)
        click('Pausar sonido');check('Real pointer click pauses only sound',state()['active']['audioPaused'] and state()['active']['phase']=='running')
        command('move',400,250);time.sleep(1);capture('collapsed')
        command('move',30,8);time.sleep(1.2);capture('menu-bar')
        check('Fullscreen persists when revealing menu bar',command('fullscreen',fixture.pid)=='true')
        recording=subprocess.Popen(['/usr/sbin/screencapture','-x','-v','-V','8','-R','475,0,520,180',str(run/'animation.mov')],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        for _ in range(3):
            command('move',400,250);time.sleep(1)
            command('move',849,16);time.sleep(1)
        recording.wait(timeout=12)
        time.sleep(.5);click('Terminar sesión')
        app.wait(timeout=6)
        report=json.loads((run/'live-notch.json').read_text())
        check('Live app verified every native control',report['passed'])
        check('Overlay did not activate the test app',report['verification']['becameActive'] is False)
except Exception as error:
    checks.append({'name':str(error),'passed':False})
finally:
    if recording and recording.poll() is None:recording.terminate()
    for process in (app,fixture):
        if process and process.poll() is None:
            process.terminate()
            try:process.wait(timeout=3)
            except subprocess.TimeoutExpired:process.kill()
    time.sleep(1)
    command('move',context['mouseX'],context['mouseY'])
    command('restore-front',context['frontPID'])
    result={'passed':all(c['passed'] for c in checks),'checks':checks,'restoredPointer':True,'restoredFrontPID':context['frontPID']}
    (run/'interaction.json').write_text(json.dumps(result,indent=2))
    print(json.dumps({'run':str(run),**result}))
raise SystemExit(0 if result['passed'] else 1)
