"""Delivery selection proves freshness by content, including prior uncommitted work."""
import json
import contextlib
import io
from unittest.mock import patch
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'verification'))
import check as delivery_check
from inputs import inventory
from evidence import coverage_plan, green_reports
from groups import GROUPS, affected_groups


class TestDeliveryReuse(unittest.TestCase):
    def test_shouldReuseGreenGroups_whenClosingPartialFailure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scenario = root / 'web/session/tests/scenarios/custom-session.js'
            scenario.parent.mkdir(parents=True)
            scenario.write_text('old expectation')
            before = inventory(root)
            runtime = root / 'verification/runtime'
            seed = runtime / '001-partial'; seed.mkdir(parents=True)
            environment = {'test': 'isolated'}
            failed = {'passed': False, 'snapshotUnchanged': True, 'sourcesUnchanged': True,
                      'environment': environment, 'inputHashes': before, 'groups': list(GROUPS),
                      'attempts': [{group: {'passed': group != 'custom',
                                            'checks': 0 if group == 'custom' else 1}
                                    for group in GROUPS}]}
            original = json.dumps(failed)
            (seed / 'summary.json').write_text(original)
            scenario.write_text('corrected expectation')
            unit = runtime / '001-unit'; unit.mkdir()
            unit_report = {**failed, 'passed': True, 'inputHashes': inventory(root), 'groups': ['unit'],
                           'attempts': [{'unit': {'passed': True, 'checks': 1}}]}
            (unit / 'summary.json').write_text(json.dumps(unit_report))
            from preflight import record_review
            record_review(root, root / 'build/reviews/custom.json', ['web/session/tests/scenarios/custom-session.js'],
                          'Reviewed the corrected custom expectation', [], environment)
            recorded = []

            def runner(command, **kwargs):
                selected = command[command.index('--result-file') + 2:]
                recorded.extend(selected)
                output = runtime / '002-corrected'; output.mkdir()
                report = {**failed, 'passed': True, 'inputHashes': inventory(root),
                          'groups': selected,
                          'attempts': [{group: {'passed': True, 'checks': 1} for group in selected}]}
                summary = output / 'summary.json'; summary.write_text(json.dumps(report))
                Path(command[command.index('--result-file') + 1]).write_text(json.dumps({'summary': str(summary)}))

            with patch.object(delivery_check, 'PROJECT', root), \
                 patch.object(delivery_check, 'environment_signature', return_value=environment), \
                 patch('execute_check.subprocess.run', side_effect=runner), \
                 patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
                delivery_check.main()
            self.assertEqual(recorded, ['unit', 'custom'])
            receipt = json.loads((runtime / '002-corrected/delivery.json').read_text())
            self.assertTrue(receipt['deliveryReady'])
            self.assertEqual(receipt['executedGroups'], ['unit', 'custom'])
            self.assertEqual(set(receipt['reusedGroups']), set(GROUPS) - {'unit'})
            self.assertEqual(receipt['reusedGroups']['core'], str(seed / 'summary.json'))
            self.assertEqual((seed / 'summary.json').read_text(), original)
            # Once custom passed on these inputs, only the mandatory unit gate remains.
            self.assertEqual(coverage_plan(inventory(root), green_reports(runtime, environment, current=inventory(root)))['groups'], ['unit'])

