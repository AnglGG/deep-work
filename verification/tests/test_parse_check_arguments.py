import contextlib
import io
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from parse_check_arguments import parse_check_arguments


class CheckArgumentsTests(unittest.TestCase):
    def test_shouldRejectIncompatibleModes_whenParsingDeliveryArguments(self):
        for options in [['--jobs', '0'], ['--quick', '--prepare'], ['--group', 'unit', '--quick'],
                        ['--base', 'HEAD', '--working-tree'], ['--base', 'HEAD', '--since', 'b'],
                        ['--snapshot', 'file', '--dry-run'], ['--record-review', 'file', '--dry-run'],
                        ['--record-review', 'review.json', '--prepare'], ['--snapshot', 'a', '--since', 'b']]:
            with self.subTest(options=options), patch.object(sys, 'argv', ['check', *options]), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as failure:
                    parse_check_arguments()
                self.assertEqual(failure.exception.code, 2)

    def test_planning_a_diff_needs_no_xcode(self):
        import check
        import json
        output = io.StringIO()
        path = 'native-swift/Tasks/Domain/tests/GroupChecks.swift'
        with patch.object(sys, 'argv', ['check', '--base', 'HEAD', '--dry-run']), \
             patch.object(check, 'changed_paths', return_value=[path]), \
             patch.object(check, 'environment_signature', side_effect=AssertionError), \
             contextlib.redirect_stdout(output):
            check.main()
        plan = json.loads(output.getvalue())
        self.assertEqual(plan['groups'], ['unit', 'swift-tasks-domain'])
        self.assertEqual(plan['selection'][0]['path'], path)
