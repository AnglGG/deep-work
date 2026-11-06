"""Functional ownership survives nested paths; test inputs never enter product builds."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from swift_registry_fixture import PROJECT, fixture, add_module
sys.path.insert(0, str(PROJECT / 'verification'))
from groups import affected_groups, GROUPS
from inputs import inventory, capture
from swift_registry import load
from swift_sources import sources
from swift_targets import build
from build_state import fingerprints


class ColocatedModulesTests(unittest.TestCase):
    def test_production_js_syntax_walk_excludes_injected_async_scenarios(self):
        from inputs import production_scripts
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ['web/main.js', 'web/sound/tests/scenarios/youtube.js', 'web/sound/tests/sound.test.js']:
                path = root / name; path.parent.mkdir(parents=True, exist_ok=True); path.write_text('')
            self.assertEqual(production_scripts(root), [root / 'web/main.js'])

    def test_selection_distinguishes_private_test_contract_shared_and_unknown(self):
        self.assertEqual(affected_groups(['native-swift/Sound/Domain/features/settings/SoundPreferences.swift']),
                         ['unit', 'swift-sound-domain'])
        self.assertEqual(affected_groups(['native-swift/Sound/Domain/tests/integration/PlaybackChecks.swift']),
                         ['unit', 'swift-sound-domain'])
        groups = set(affected_groups(['native-swift/Sound/Domain/apis/domain_to_domain/SoundPorts.swift']))
        self.assertTrue({'unit', 'swift-sound-domain', 'swift-sound-adapter', 'swift-sound-ui', 'swift-desktop'} <= groups)
        self.assertNotIn('swift-calendar-domain', groups)
        self.assertEqual(set(affected_groups(['native-swift/Sound/Domain/features/local/SoundActions.swift'])), groups)
        self.assertTrue(groups <= set(affected_groups(['native-swift/Sound/Domain/removed-public.swift'])))
        for path in ['native-swift/Shared/Contracts/apis/domain_to_domain/SettingsPorts.swift',
                     'scripts/swift_sources.py', 'native-swift/Unregistered/Source.swift']:
            self.assertEqual(affected_groups([path]), list(GROUPS), path)
        for helper in ['swift_boundaries.py', 'swift_registry_smoke.py', 'swift_registry_fixture.py']:
            self.assertEqual(affected_groups(['scripts/tests/' + helper]), ['unit', 'swift-session'])
        self.assertEqual(affected_groups(['native-swift/Session/Domain/tests/persistence/JournalChecks.swift']),
                         ['unit', 'swift-history-persistence'])

    def test_real_product_commands_exclude_every_colocated_test_and_testability(self):
        modules = load(PROJECT)
        with patch('swift_targets.subprocess.run') as run:
            build(PROJECT, PROJECT / 'build/command-inspection', module='DesktopComposition')
        commands = [call.args[0] for call in run.call_args_list]
        self.assertTrue(commands)
        for cmd in commands:
            self.assertNotIn('-enable-testing', cmd)
            self.assertFalse(any('/tests/' in str(arg) for arg in cmd), cmd)
        for name, module in modules.items():
            self.assertTrue((PROJECT / module['path'] / 'tests').is_dir())
            self.assertTrue(all('/tests/' not in str(path) for path in sources(PROJECT, name, module)))

    def test_test_only_change_is_captured_and_invalidates_evidence_but_not_product_build(self):
        with tempfile.TemporaryDirectory() as directory:
            root = fixture(Path(directory) / 'project')
            before = fingerprints(root)
            path = root / 'native-swift/Sound/Domain/tests/integration/PlaybackChecks.swift'
            old = inventory(root)
            path.write_text(path.read_text() + '\n// fixture change\n')
            self.assertEqual(fingerprints(root), before)
            self.assertNotEqual(inventory(root), old)
            frozen = Path(directory) / 'snapshot'
            self.assertEqual(capture(root, frozen), inventory(root))
            self.assertEqual((frozen / path.relative_to(root)).read_bytes(), path.read_bytes())

    def test_nested_discovery_rejects_duplicate_names_and_keeps_new_modules_extensible(self):
        with tempfile.TemporaryDirectory() as directory:
            root = fixture(Path(directory))
            module = add_module(root, 'NestedFeature')
            origin = root / 'native-swift/NestedFeature'
            nested = root / 'native-swift/Area/Feature'
            nested.parent.mkdir(); origin.rename(nested)
            module['tests']['harness'] = 'native-swift/Area/Feature/tests'
            (nested / 'module.json').write_text(json.dumps(module))
            self.assertIn('NestedFeature', load(root))
            other = root / 'native-swift/Duplicate'; other.mkdir()
            (other / 'module.json').write_text(json.dumps(module))
            with self.assertRaisesRegex(ValueError, 'Duplicate'): load(root)
