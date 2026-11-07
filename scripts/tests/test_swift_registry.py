"""Extensibility must not weaken ownership, import or cycle guards."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from swift_registry_fixture import fixture, add_module, write_manifest, PROJECT
sys.path.insert(0, str(PROJECT / 'scripts'))
from swift_registry import load, ordered
from swift_targets import build


class SwiftRegistryTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = fixture(Path(self.directory.name))

    def test_front_can_extend_build_with_just_owned_manifest_sources_and_harness(self):
        for name in ['RegistrySession', 'RegistryHistory', 'RegistryCalendar', 'RegistrySound', 'RegistryShell']:
            name = add_module(self.root, name)['name']
            modules = load(self.root)
            self.assertEqual(ordered(modules, [name]), ['Sessions', name])
            with patch('swift_targets.subprocess.run') as run:
                binary = build(self.root, self.root / ('output-' + name), module=name, test=True)
            self.assertEqual(binary.name, name + 'Checks')
            self.assertEqual(run.call_count, 3)
            self.assertIn(str(self.root / modules[name]['tests']['harness'] / 'main.swift'), run.call_args.args[0])

    def test_b1_harness_does_not_build_unrelated_fronts(self):
        name = add_module(self.root)['name']
        with patch('swift_targets.subprocess.run') as run:
            build(self.root, self.root / 'b1-output')
        libraries = [call.args[0][call.args[0].index('-module-name') + 1]
                     for call in run.call_args_list if '-module-name' in call.args[0]]
        self.assertNotIn(name, libraries)
        self.assertIn('Composition', libraries)

    def test_unknown_dependency_and_cycle_fail(self):
        value = add_module(self.root)
        name = value['name']
        value['dependencies'] = ['Ghost']
        write_manifest(self.root, name, value)
        with self.assertRaisesRegex(ValueError, 'Unknown dependency'): load(self.root)
        value['dependencies'] = [name]
        write_manifest(self.root, name, value)
        with self.assertRaisesRegex(ValueError, 'cycle'): load(self.root)

    def test_missing_owner_unknown_keys_and_foreign_sources_fail(self):
        value = add_module(self.root)
        name = value['name']
        for field, invalid in [('owner', ''), ('extraSources', ['native/App/main.swift']), ('consumers', ['Ghost'])]:
            bad = dict(value, **{field: invalid})
            write_manifest(self.root, name, bad)
            with self.assertRaises(ValueError): load(self.root)
        write_manifest(self.root, name, dict(value, bypass=True))
        with self.assertRaises(ValueError): load(self.root)

    def test_unknown_and_cross_domain_imports_cannot_hide_behind_manifest(self):
        name = add_module(self.root)['name']
        path = self.root / 'native-swift' / name / 'apis/domain_to_domain/Feature.swift'
        for source in ['import Ghost', 'import Sessions', '@testable import Sessions', 'public import Sessions', 'import Foundation; import Sessions', '@_exported import Ghost']:
            path.write_text(source)
            with self.assertRaises(ValueError): load(self.root)
        path.write_text('import Foundation\n')
        ghost = self.root / 'native-swift/Ghost'
        ghost.mkdir()
        (ghost / 'Source.swift').write_text('import Foundation\n')
        with self.assertRaisesRegex(ValueError, 'Unowned'): load(self.root)

    def test_device_colour_spaces_are_rejected_in_production(self):
        name = add_module(self.root)['name']
        path = self.root / 'native-swift' / name / 'apis/domain_to_domain/Feature.swift'
        for source in ['let s = CGColorSpaceCreateDeviceRGB()', 'let c = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)',
                       'let c = NSColor(deviceWhite: 0.5, alpha: 1)', 'let c = color.usingColorSpace(.deviceRGB)']:
            path.write_text('import Foundation\n' + source + '\n')
            with self.assertRaisesRegex(ValueError, 'Device colour space'): load(self.root)
        path.write_text('import Foundation\n// CGColorSpaceCreateDeviceRGB() is not used\nlet s = CGColorSpace(name: CGColorSpace.sRGB)\n')
        load(self.root)

    def test_framework_and_harness_contracts_are_guarded_without_a_line_limit(self):
        value = add_module(self.root)
        name = value['name']
        write_manifest(self.root, name, dict(value, kind='rules', frameworks=['AppKit']))
        with self.assertRaises(ValueError): load(self.root)
        write_manifest(self.root, name, value)
        path = self.root / 'native-swift' / name / 'apis/domain_to_domain/Feature.swift'
        path.write_text('\n' * 101)
        self.assertIn(name, load(self.root))
        path.write_text('import Foundation\n')
        harness = self.root / value['tests']['harness'] / 'main.swift'
        original = harness.read_text()
        harness.write_text('\n' * 101)
        self.assertIn(name, load(self.root))
        harness.write_text(original)
        value['tests']['harness'] = 'verification/swift'
        write_manifest(self.root, name, value)
        with self.assertRaisesRegex(ValueError, 'harness'): load(self.root)
