"""Selection and evidence invalidation include test-only consumers."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from swift_registry_fixture import PROJECT, fixture, add_module, write_manifest


class SwiftHarnessSelectionTests(unittest.TestCase):
    def test_provider_changes_reach_harness_not_downstream_production(self):
        with tempfile.TemporaryDirectory() as directory:
            root = fixture(Path(directory))
            provider = add_module(root, 'RegistryProvider')
            consumer = add_module(root, 'RegistryConsumer')
            downstream = add_module(root, 'RegistryDownstream')
            consumer['tests']['dependencies'] = [provider['name']]
            downstream['dependencies'] = [consumer['name']]
            for value in [consumer, downstream]:
                write_manifest(root, value['name'], value)
            shutil.copytree(PROJECT / 'scripts', root / 'scripts')
            for path in (PROJECT / 'verification').glob('*.py'):
                shutil.copy2(path, root / 'verification' / path.name)
            script = '''
import sys
sys.path.insert(0, 'verification')
from groups import affected_groups, feedback_groups
from evidence import coverage_plan
provider, consumer, downstream = sys.argv[1:]
path = 'native-swift/' + provider + '/apis/domain_to_domain/Feature.swift'
expected = {'unit', 'swift-' + provider.lower(), 'swift-' + consumer.lower()}
assert set(affected_groups([path])) == expected
assert set(feedback_groups([path])) == expected
report = [(None, {path: 'old'}, {'swift-' + consumer.lower(), 'swift-' + downstream.lower()})]
plan = coverage_plan({path: 'new'}, report)
assert 'swift-' + consumer.lower() in plan['missingGroups']
assert 'swift-' + downstream.lower() in plan['reusedGroups']
'''
            subprocess.run([sys.executable, '-c', script, provider['name'], consumer['name'], downstream['name']],
                           cwd=root, check=True, capture_output=True, text=True)
