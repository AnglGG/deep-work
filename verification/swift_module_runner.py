"""Run a declared isolated module harness; B1 keeps all its original scenarios."""
import json
import subprocess
from swift_registry import load
from swift_targets import build


def run_swift_group(project, group, root, log):
    modules = load(project)
    spec = next({'module': name, 'tests': test} for name, module in modules.items()
                for test in [module['tests'], *module['tests'].get('suites', [])] if test['group'] == group)
    name = spec['module']
    if spec['tests']['runner'] == 'session':
        from swift_runner import run_swift_session
        return run_swift_session(project, root, log)
    binary = build(project, root / 'modules', log, module=spec['module'], test=True, test_spec=spec['tests'])
    if group == 'swift-desktop':
        from desktop_bundle import desktop_bundle
        binary = desktop_bundle(project, root, binary, log)
    arguments = [str(binary), str(root)]
    if group == 'swift-session-ui': arguments.append(str(project / spec['tests']['harness'] / 'reference'))
    if group == 'swift-sound-adapter': arguments += ['--resources', str(project)]
    subprocess.run(arguments, check=True, stdout=log, stderr=log, timeout=120)
    if name == 'Infrastructure':
        subprocess.run([str(binary), str(root), '--restore'], check=True, stdout=log, stderr=log, timeout=120)
        restored = json.loads((root / 'native-restore.json').read_text())
        assert restored['passed'] and restored['checks'] and all(c['passed'] for c in restored['checks']), restored
    report = json.loads((root / 'native-module.json').read_text())
    assert report['passed'] is True and report['checks'], report
    assert all(check['passed'] is True for check in report['checks']), report
    assert report['verification']['becameActive'] is False and report['windowCountVisible'] == 0, report
    assert report['nativeAudio']['outputMuted'] is True, report
    if spec['tests']['visual']: assert list(root.glob('*.png')), 'Visual module must produce PNG evidence'
    return len(report['checks'])
