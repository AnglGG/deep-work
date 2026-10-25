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
        from swift_registry import load
        modules = load(PROJECT)
        self.assertTrue(modules)
        for path in (PROJECT / 'native-swift').rglob('*.swift'):
            self.assertIsNotNone(surface_contract(str(path.relative_to(PROJECT))), str(path))

    def test_product_graph_has_only_youtube_webkit_and_native_entry(self):
        from swift_registry import load, ordered
        modules = load(PROJECT)
        graph = ordered(modules, ['DesktopComposition'])
        self.assertEqual([name for name in graph if 'WebKit' in modules[name]['frameworks']], ['SoundAdapter'])
        entry = (PROJECT / 'native-entry/main.swift').read_text()
        self.assertIn('DesktopProduction.launch', entry)
        self.assertNotRegex(entry, r'WebBridge|WKWebView|AppDelegate\(')
        recipe = (PROJECT / 'scripts/native_app_build.py').read_text()
        self.assertIn("module='DesktopComposition'", recipe)
        self.assertNotIn("copytree(project / 'web'", recipe)
        self.assertIn('swift-desktop', affected_groups(['native-entry/main.swift']))

    def test_mutating_or_public_contract_changes_reach_actual_consumers(self):
        self.assertEqual(affected_groups(['native-swift/Session/UI/NativeDial.swift']), ['unit', 'swift-session-ui', 'swift-session-features'])
        for path in ['native-swift/Shared/Infrastructure/apis/domain_to_domain/CompatibleSessionStore.swift',
                     'native-swift/Shared/Contracts/apis/domain_to_domain/IntegrationPorts.swift']:
            self.assertIn('core', affected_groups([path]))
            self.assertIn('swift-session', affected_groups([path]))

    def test_native_fixture_has_no_external_effect_adapters_or_foreground_operations(self):
        from swift_registry import load
        harnesses = {module['tests']['harness'] for module in load(PROJECT).values()}
        for path in (path for harness in harnesses for path in (PROJECT / harness).glob('*.swift')):
            text = path.read_text()
            self.assertLessEqual(len(text.splitlines()), 100, str(path))
            self.assertNotRegex(text, r'orderFront|makeKeyAndOrderFront|activate\(|CGEvent|AVAudioPlayer|EKEventStore')
        self.assertIn('setActivationPolicy(.prohibited)', (PROJECT / 'native-swift/Composition/Session/tests/main.swift').read_text())


if __name__ == '__main__': unittest.main()
