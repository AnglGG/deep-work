"""Build once and exercise a module in a fresh directory, including its restore phase."""
import json
import subprocess
from swift_registry import load
from swift_targets import build


def suite(project, group):
    # The registry smoke test adds disposable modules to its own project.
    return next((name, test) for name, module in load(project).items()
                for test in [module['tests'], *module['tests'].get('suites', [])]
                if test['group'] == group)


def prepare_module(project, group, root, log, *, slot='swift-desktop', selected=None):
    name, spec = selected or suite(project, group)
    binary = build(project, root / 'modules', log, module=name, test=True, test_spec=spec)
    if group == 'swift-desktop':
        from desktop_bundle import desktop_bundle
        binary = desktop_bundle(project, root, binary, log, slot=slot)
    extra = []
    if group == 'swift-session-ui':
        extra.append(str(project / spec['harness'] / 'reference'))
    if group == 'swift-sound-adapter':
        extra += ['--resources', str(project)]

    def run(directory):
        arguments = [str(binary), str(directory), *extra]
        subprocess.run(arguments, check=True, stdout=log, stderr=log, timeout=120)
        if name == 'Infrastructure':
            subprocess.run([*arguments, '--restore'], check=True, stdout=log, stderr=log, timeout=120)
        return read_checks(directory, restore=name == 'Infrastructure', visual=spec['visual'])
    return run


def module_phases(directory):
    """The parent may finish after a child restore. Identify each report by path."""
    parent = directory / 'native-module.json'
    children = sorted(path for path in directory.rglob('native-*.json') if path != parent)
    for path in [parent, *children]:
        report = json.loads(path.read_text())
        if (report['verification']['becameActive'] is not False or report['windowCountVisible'] != 0
                or report['nativeAudio']['outputMuted'] is not True):
            raise ValueError(f'Invalid module report: {path}')
        prefix = '' if path == parent else path.relative_to(directory).as_posix() + '::'
        yield prefix, report


def read_checks(directory, *, restore=False, visual=False):
    if restore and not (directory / 'native-restore.json').is_file():
        raise ValueError('Missing restoration report')
    names = []
    for prefix, report in module_phases(directory):
        if (report['passed'] is not True or not report['checks']
                or any(c['passed'] is not True for c in report['checks'])):
            raise ValueError(f'Invalid module report: {directory} {prefix}')
        names.extend(prefix + c['name'] for c in report['checks'])
    if visual and not any(directory.glob('*.png')):
        raise ValueError('Visual module must produce PNG evidence')
    return names


def run_swift_group(project, group, root, log):
    selected = suite(project, group)
    if selected[1]['runner'] == 'session':
        from swift_runner import run_swift_session
        return run_swift_session(project, root, log)
    return len(prepare_module(project, group, root, log, selected=selected)(root))
