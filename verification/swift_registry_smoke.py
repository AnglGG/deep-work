"""Compile/run five disposable fronts using only their manifests, sources and harness."""
import json
import shutil
import subprocess
import sys
from swift_registry import load


def validate_registry_extensions(project, root, log):
    from swift_module_runner import run_swift_group
    sandbox = root / 'extension-project'
    shutil.copytree(project / 'native-swift', sandbox / 'native-swift')
    for harness in ['swift', 'swift-modules']:
        source = project / 'verification' / harness
        if source.is_dir():
            shutil.copytree(source, sandbox / 'verification' / harness)
    names = []
    for stem in ['RegistrySession', 'RegistryHistory', 'RegistryCalendar', 'RegistrySound', 'RegistryShell']:
        name, suffix = stem, 0
        while any((sandbox / path / name).exists() for path in ['native-swift', 'verification/swift-modules']):
            suffix += 1
            name = stem + str(suffix)
        names.append(name)
    for name in names:
        directory = sandbox / 'native-swift' / name
        api = directory / 'apis/domain_to_domain'
        api.mkdir(parents=True)
        (directory / 'interfaces').mkdir()
        (directory / 'interfaces/Sessions.swift').write_text('import Sessions\npublic typealias Configuration = Sessions.SessionConfiguration\n')
        (api / 'Feature.swift').write_text('public func fixtureMinutes() -> Int { Configuration().minutes }\n')
        harness = 'verification/swift-modules/' + name
        (sandbox / harness).mkdir(parents=True)
        (sandbox / harness / 'main.swift').write_text('import Foundation\nimport ' + name + '''
let passed = fixtureMinutes() == 45
let report: [String: Any] = ["passed": passed, "checks": [["name": "consumer API", "passed": passed]],
    "verification": ["becameActive": false], "windowCountVisible": 0, "nativeAudio": ["outputMuted": true]]
let root = URL(fileURLWithPath: CommandLine.arguments[1])
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))
if !passed { exit(1) }
''')
        manifest = dict(name=name, owner=name, state='disposable consumer fixture', api='apis/domain_to_domain', sources='**/*.swift',
            consumers=['verification'], dependencies=['Sessions'], frameworks=['Foundation'], extraSources=[],
            impact='local', kind='rules', tests=dict(group='swift-' + name.lower(), harness=harness, runner='module', visual=False))
        (directory / 'module.json').write_text(json.dumps(manifest))
    shutil.copytree(project / 'scripts', sandbox / 'scripts')
    for path in (project / 'verification').glob('*.py'):
        shutil.copy2(path, sandbox / 'verification' / path.name)
    selection = """
import sys
sys.path.insert(0, 'verification')
from groups import GROUPS, affected_groups, feedback_groups
from contracts import surface_contract
from swift_contracts import REGISTRY
for name in sys.argv[1:]:
    group = REGISTRY[name]['tests']['group']
    path = 'native-swift/' + name + '/apis/domain_to_domain/Feature.swift'
    assert group in GROUPS and affected_groups([path]) == ['unit', group]
    assert feedback_groups([path]) == ['unit', group]
    assert surface_contract(path)['owner'] == 'swift-' + name.lower()
    assert group in affected_groups(['native-swift/Sessions/apis/domain_to_domain/SessionPorts.swift'])
"""
    subprocess.run([sys.executable, '-c', selection, *names], cwd=sandbox, check=True, stdout=log, stderr=log)
    modules = load(sandbox)
    count = 0
    for name in names:
        destination = root / ('extension-' + name)
        destination.mkdir()
        count += run_swift_group(sandbox, modules[name]['tests']['group'], destination, log)
    return count
