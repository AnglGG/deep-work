"""Disposable source tree for registry tests; never touches personal state."""
import json
from pathlib import Path
import shutil

PROJECT = Path(__file__).resolve().parents[2]


def fixture(root):
    shutil.copytree(PROJECT / 'native-swift', root / 'native-swift')
    (root / 'verification/swift').mkdir(parents=True)
    (root / 'verification/swift/main.swift').write_text('// Existing B1 harness entry\n')
    return root


def add_module(root, name='HistoryUI'):
    directory = root / 'native-swift' / name
    api = directory / 'apis/domain_to_domain'
    api.mkdir(parents=True)
    (api / 'Feature.swift').write_text('import Foundation\npublic let featureReady = true\n')
    harness = 'verification/swift-modules/' + name
    (root / harness).mkdir(parents=True)
    (root / harness / 'main.swift').write_text('import ' + name + '\nprecondition(featureReady)\n')
    value = dict(name=name, owner='history', state='test feature', api='apis/domain_to_domain', sources='**/*.swift',
        consumers=['verification'], dependencies=['Sessions'], frameworks=['Foundation'], extraSources=[],
        impact='local', kind='ui', tests=dict(group='swift-' + name.lower(), harness=harness, runner='module', visual=False))
    write_manifest(root, name, value)
    return value


def write_manifest(root, name, value):
    (root / 'native-swift' / name / 'module.json').write_text(json.dumps(value))
