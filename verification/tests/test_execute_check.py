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
from groups import GROUPS, affected_groups


class TestExecuteCheck(unittest.TestCase):
    def test_shouldRejectDelivery_whenSelectionInputsChange(self):
        for edit_during_selection in [False, True]:
            with self.subTest(edit_during_selection=edit_during_selection), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                web = root / 'web/progress/progress-view.js'
                web.parent.mkdir(parents=True)
                web.write_text('current presentation')
                runtime = root / 'verification/runtime'
                seed = runtime / 'seed'; seed.mkdir(parents=True)
                environment = {'test': 'isolated'}
                before = inventory(root)
                base = {'passed': True, 'snapshotUnchanged': True, 'sourcesUnchanged': True,
                        'environment': environment, 'inputHashes': before, 'groups': list(GROUPS),
                        'attempts': [{group: {'passed': True, 'checks': 1} for group in GROUPS}]}
                (seed / 'summary.json').write_text(json.dumps(base))
                recorded = []
                def runner(command, **kwargs):
                    # This fake tests the delivery CLI contract, not application behavior.
                    selected = command[command.index('--result-file') + 2:]
                    recorded.extend(selected)
                    if edit_during_selection: web.write_text('changed after selection')
                    output = runtime / 'executed'; output.mkdir()
                    report = {**base, 'inputHashes': inventory(root), 'groups': selected,
                              'attempts': [{group: {'passed': True, 'checks': 1} for group in selected}]}
                    summary = output / 'summary.json'; summary.write_text(json.dumps(report))
                    Path(command[command.index('--result-file') + 1]).write_text(json.dumps({'summary': str(summary)}))
                with patch.object(delivery_check, 'PROJECT', root), \
                     patch.object(delivery_check, 'environment_signature', return_value=environment), \
                     patch('execute_check.subprocess.run', side_effect=runner), \
                     patch.object(sys, 'argv', ['check']), contextlib.redirect_stdout(io.StringIO()):
                    if edit_during_selection:
                        with self.assertRaisesRegex(RuntimeError, 'después de seleccionar'):
                            delivery_check.main()
                        self.assertFalse((runtime / 'executed/delivery.json').exists())
                    else:
                        delivery_check.main()
                        receipt = json.loads((runtime / 'executed/delivery.json').read_text())
                        self.assertTrue(receipt['deliveryReady'])
                        self.assertEqual(receipt['executedGroups'], ['unit'])
                        self.assertIn('calendar', receipt['reusedGroups'])
                self.assertEqual(recorded, ['unit'])

