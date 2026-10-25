"""Run a declared isolated module harness; B1 keeps all its original scenarios."""
import json
import subprocess
from swift_registry import load
from swift_targets import build


def run_swift_group(project, group, root, log):
    modules = load(project)
    name = next(name for name, module in modules.items() if module['tests']['group'] == group)
    spec = {'module': name, 'tests': modules[name]['tests']}
    if spec['tests']['runner'] == 'session':
        from swift_runner import run_swift_session
        return run_swift_session(project, root, log)
    binary = build(project, root / 'modules', log, module=spec['module'], test=True)
    if group == 'swift-desktop':
        from desktop_bundle import desktop_bundle
        binary = desktop_bundle(project, root, binary, log)
    subprocess.run([str(binary), str(root)], check=True, stdout=log, stderr=log, timeout=120)
    report = json.loads((root / 'native-module.json').read_text())
    assert report['passed'] is True and report['checks'], report
    assert all(check['passed'] is True for check in report['checks']), report
    assert report['verification']['becameActive'] is False and report['windowCountVisible'] == 0, report
    assert report['nativeAudio']['outputMuted'] is True, report
    if spec['tests']['visual']: assert list(root.glob('*.png')), 'Visual module must produce PNG evidence'
    return len(report['checks'])
