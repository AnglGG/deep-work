"""Module coverage, conservative expansion and preservation of existing scenarios."""
import hashlib
import json
from pathlib import Path
import sys
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'verification'))
from contracts import MODULES, SURFACES, surface_contract
from groups import GROUPS, QUICK_GROUPS, SERIAL_GROUPS, affected_groups, feedback_groups


class ModuleContractTests(unittest.TestCase):
    def test_every_production_file_has_an_owner_and_known_verification_groups(self):
        for directory in ('web', 'native'):
            for path in (PROJECT / directory).rglob('*'):
                if path.suffix not in ('.js', '.css', '.html', '.swift'): continue
                contract = surface_contract(str(path.relative_to(PROJECT)))
                self.assertIsNotNone(contract, str(path))
                self.assertIn(contract['owner'], MODULES)
        for contract in MODULES.values():
            self.assertTrue(contract['state'] and contract['public'] and contract['consumers'])
            self.assertTrue(set(contract['quick']) <= QUICK_GROUPS)
        for pattern, owner, quick, integration, visual in SURFACES:
            self.assertIn(owner, MODULES)
            self.assertTrue(set(quick) <= QUICK_GROUPS)
            self.assertTrue(set(quick + visual + ([] if integration == 'all' else integration)) <= GROUPS.keys(), pattern)

    def test_all_168_existing_scenario_instances_remain_and_restore_chains_stay_ordered(self):
        added = {'session-ui', 'progress-ui', 'sound-ui', 'calendar-ui'}
        previous = [list(entry) for group, entries in GROUPS.items() if group not in added for entry in entries if entry[0] not in ('calendar-segments', 'agenda-appearance', 'schedule-appearance', 'planning-appearance')]
        self.assertEqual(sum(entry[0] == 'planning-appearance' for entry in GROUPS['calendar-appearance']), 4)
        self.assertEqual(sum(entry[0] == 'agenda-appearance' for entry in GROUPS['calendar-appearance']), 4)
        self.assertEqual(sum(entry[0] == 'schedule-appearance' for entry in GROUPS['calendar-appearance']), 6)
        self.assertEqual([entry[0] for entry in GROUPS['calendar-ui']], ['calendar-ui', 'schedule-ui', 'planning-ui', 'planning-restore'])
        self.assertEqual(len(previous), 168)
        digest = hashlib.sha256(json.dumps(sorted(previous, key=repr)).encode()).hexdigest()
        self.assertEqual(digest, 'b28d345304e430caf3e7fc6c6d8bfd57387dd644d255d76212b8ec1f353eda0c')
        for group, chain in {
            'core': ['smoke', 'restore', 'controls', 'restore-controls', 'background', 'progress', 'review', 'legacy-review-restore'],
            'calendar': ['calendar-segments', 'calendar', 'calendar-restore', 'calendar-live'],
            'calendar-planning': ['upcoming', 'upcoming-restore'],
            'premium-dial': ['premium-dial', 'premium-dial-restore'],
            'stopwatch': ['stopwatch', 'stopwatch-restore', 'stopwatch-recover-running'],
        }.items():
            self.assertEqual([name for name, _, _ in GROUPS[group]], chain)
        self.assertIn('calendar-appearance', SERIAL_GROUPS, 'Existing visual scenarios play local music')

    def test_local_ui_changes_keep_their_consumers_without_dragging_unrelated_modules(self):
        history = affected_groups(['web/progress/progress-view.js'])
        self.assertIn('progress-ui', history)
        self.assertNotIn('calendar', history)
        library = affected_groups(['web/sound/youtube-library-view.js'])
        self.assertIn('youtube-appearance', library)
        self.assertNotIn('appearance', library)
        calendar = affected_groups(['web/calendar/calendar-view.js'])
        self.assertTrue({'calendar-ui', 'calendar', 'calendar-planning', 'calendar-appearance'} <= set(calendar))
        self.assertNotIn('core', calendar)
        self.assertNotIn('appearance', calendar)
        self.assertNotIn('native-audio', calendar)
        self.assertIn('calendar-ui', feedback_groups(['web/calendar/tests/scenarios/calendar-ui.js']))
        self.assertIn('calendar-appearance', feedback_groups(['web/calendar/tests/scenarios/calendar-appearance.js'], visual=True))
        # Persistence and wiring still have an unknown/transversal impact.
        for path in ['web/state/store.js', 'web/main.js', 'verification/runner.py', 'unknown.extension']:
            self.assertEqual(affected_groups([path]), list(GROUPS))

    def test_feedback_for_each_module_is_quick_and_does_not_claim_delivery(self):
        for path in ['web/session/session-view.js', 'web/progress/progress-view.js',
                     'web/calendar/calendar-client.js', 'web/sound/sound-view.js',
                     'web/state/access.js', 'native/Calendar/calendar.swift', 'verification/check.py']:
            quick = feedback_groups([path])
            self.assertIn('unit', quick)
            self.assertTrue(set(quick) <= QUICK_GROUPS)

    def test_local_control_client_is_owned_by_desktop_and_keeps_broad_integration(self):
        path = 'scripts/deep-work-history.py'
        self.assertEqual(surface_contract(path)['owner'], 'swift-desktopcomposition')
        self.assertIn('swift-desktop', feedback_groups([path]))
        self.assertEqual(affected_groups([path]), list(GROUPS))


if __name__ == '__main__': unittest.main()
