"""Structural contracts for the Swift replacement, without grandfathering new files."""
from pathlib import Path
import re
import sys
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'verification'))
from contracts import surface_contract
from groups import affected_groups


class SwiftMigrationTests(unittest.TestCase):
    def test_every_swift_file_is_owned_small_and_has_no_hidden_cross_domain_import(self):
        graph = {}
        allowed = {'Sessions': set(), 'Contracts': set(), 'SessionUI': {'Sessions'},
                   'Infrastructure': {'Sessions'}, 'Composition': {'Sessions', 'Contracts', 'SessionUI', 'Infrastructure'}}
        for path in (PROJECT / 'native-swift').rglob('*.swift'):
            text = path.read_text()
            self.assertLessEqual(len(text.splitlines()), 100, str(path))
            self.assertIsNotNone(surface_contract(str(path.relative_to(PROJECT))), str(path))
            module = path.relative_to(PROJECT / 'native-swift').parts[0]
            imports = set(re.findall(r'^import (\w+)', text, re.M))
            dependencies = imports & allowed.keys()
            self.assertTrue(dependencies <= allowed[module], str(path))
            if dependencies and module != 'Composition': self.assertIn('interfaces', path.parts, str(path))
            graph.setdefault(module, set()).update(dependencies)
            if module == 'Sessions':
                self.assertFalse(imports & {'AppKit', 'SwiftUI', 'WebKit', 'EventKit', 'Infrastructure'}, str(path))
        def visit(module, stack):
            self.assertNotIn(module, stack)
            for dependency in graph.get(module, []): visit(dependency, stack + [module])
        for module in graph: visit(module, [])

    def test_mutating_or_public_contract_changes_reach_actual_consumers(self):
        self.assertIn('swift-session', affected_groups(['native-swift/SessionUI/NativeDial.swift']))
        for path in ['native-swift/Infrastructure/CompatibleSessionStore.swift',
                     'native-swift/Contracts/apis/domain_to_domain/IntegrationPorts.swift']:
            self.assertIn('core', affected_groups([path]))
            self.assertIn('swift-session', affected_groups([path]))

    def test_native_fixture_has_no_external_effect_adapters_or_foreground_operations(self):
        for path in (PROJECT / 'verification/swift').glob('*.swift'):
            text = path.read_text()
            self.assertLessEqual(len(text.splitlines()), 100, str(path))
            self.assertNotRegex(text, r'orderFront|makeKeyAndOrderFront|activate\(|CGEvent|AVAudioPlayer|EKEventStore')
        self.assertIn('setActivationPolicy(.prohibited)', (PROJECT / 'verification/swift/main.swift').read_text())


if __name__ == '__main__': unittest.main()
