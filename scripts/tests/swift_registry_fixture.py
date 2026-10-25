"""Disposable source tree for registry tests; never touches personal state."""
import json
from pathlib import Path
import shutil
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from swift_registry import load

PROJECT = Path(__file__).resolve().parents[2]


def fixture(root, project=None):
    project = project or PROJECT
    shutil.copytree(project / 'native-swift', root / 'native-swift')
    (root / 'verification').mkdir(parents=True, exist_ok=True)
    for manifest in (root / 'native-swift').rglob('module.json'):
        for relative in json.loads(manifest.read_text())['extraSources']:
            target = root / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(project / relative, target)
    return root


def add_module(root, name='RegistryFixture'):
    stem, suffix = name, 0
    existing = {json.loads(p.read_text())['name'] for p in (root / 'native-swift').rglob('module.json')}
    while name in existing:
        suffix += 1
        name = stem + str(suffix)
    directory = root / 'native-swift' / name
    api = directory / 'apis/domain_to_domain'
    api.mkdir(parents=True)
    (api / 'Feature.swift').write_text('import Foundation\npublic let featureReady = true\n')
    harness = 'native-swift/' + name + '/tests'
    (root / harness).mkdir(parents=True, exist_ok=True)
    (root / harness / 'main.swift').write_text('import ' + name + '\nprecondition(featureReady)\n')
    value = dict(name=name, owner='history', state='test feature', api='apis/domain_to_domain', sources='**/*.swift',
        consumers=['verification'], dependencies=['Sessions'], frameworks=['Foundation'], extraSources=[],
        impact='local', kind='ui', tests=dict(group='swift-' + name.lower(), harness=harness, runner='module', visual=False))
    write_manifest(root, name, value)
    return value


def write_manifest(root, name, value):
    (root / 'native-swift' / name / 'module.json').write_text(json.dumps(value))
