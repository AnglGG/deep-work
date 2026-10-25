"""Test-only providers are linked by harnesses, never imported by production."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from swift_registry_fixture import PROJECT, fixture, add_module, write_manifest
sys.path.insert(0, str(PROJECT / 'scripts'))
sys.path.insert(0, str(PROJECT / 'verification'))
from swift_registry import load, ordered
from swift_targets import build
import swift_contracts


class SwiftHarnessDependenciesTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = fixture(Path(directory.name))
        self.value = add_module(self.root)
        self.name = self.value['name']
        self.value['tests']['dependencies'] = ['Infrastructure']
        self.save()

    def save(self):
        write_manifest(self.root, self.name, self.value)

    def test_only_test_build_compiles_and_links_provider(self):
        modules = load(self.root)
        self.assertEqual(ordered(modules, [self.name]), ['Sessions', self.name])
        for test in [False, True]:
            with patch('swift_targets.subprocess.run') as run:
                build(self.root, self.root / str(test), module=self.name, test=test)
            commands = [call.args[0] for call in run.call_args_list]
            libraries = [cmd[cmd.index('-module-name') + 1] for cmd in commands if '-module-name' in cmd]
            self.assertEqual('Infrastructure' in libraries, test)
            own = next(cmd for cmd in commands if '-module-name' in cmd and cmd[cmd.index('-module-name') + 1] == self.name)
            self.assertNotIn('-lInfrastructure', own)
            if test: self.assertIn('-lInfrastructure', commands[-1])
        path = self.root / 'native-swift' / self.name / 'apis/domain_to_domain/Feature.swift'
        path.write_text('import Infrastructure\n')
        with self.assertRaisesRegex(ValueError, 'Forbidden import'): load(self.root)

    def test_unknown_invalid_dependencies_and_production_cycles_fail(self):
        for dependencies in [['Ghost'], 'Infrastructure', [3], ['']]:
            self.value['tests']['dependencies'] = dependencies
            self.save()
            with self.assertRaises(ValueError): load(self.root)
        self.value['tests']['dependencies'] = ['Infrastructure']
        self.value['dependencies'] = [self.name]
        self.save()
        with self.assertRaisesRegex(ValueError, 'cycle'): load(self.root)

    def test_harness_edges_do_not_create_false_production_cycles_or_transitive_edges(self):
        other = add_module(self.root, 'RegistryConsumer')
        other['dependencies'] = [self.name]
        other['tests']['dependencies'] = []
        write_manifest(self.root, other['name'], other)
        self.value['tests']['dependencies'] = [other['name']]
        self.save()
        modules = load(self.root)  # Harness -> downstream library is a DAG.
        with patch.object(swift_contracts, 'REGISTRY', modules):
            groups = swift_contracts.consumer_groups(other['name'])
        self.assertIn(self.value['tests']['group'], groups)
        self.assertIn(other['tests']['group'], groups)
        self.value['tests']['dependencies'] = ['Infrastructure']
        self.save()
        with patch.object(swift_contracts, 'REGISTRY', load(self.root)):
            groups = swift_contracts.consumer_groups('Infrastructure')
        self.assertIn(self.value['tests']['group'], groups)
        self.assertNotIn(other['tests']['group'], groups)

    def test_metal_is_available_to_ui_and_adapters_but_not_rules(self):
        for kind in ['ui', 'adapter', 'rules']:
            self.value.update(kind=kind, frameworks=['Foundation', 'Metal'])
            self.save()
            if kind == 'rules':
                with self.assertRaisesRegex(ValueError, 'Framework in rules'): load(self.root)
            else:
                self.assertIn(self.name, load(self.root))
