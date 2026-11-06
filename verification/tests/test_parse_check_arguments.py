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
                        ['--record-review', 'review.json', '--prepare'], ['--snapshot', 'a', '--since', 'b']]:
            with self.subTest(options=options), patch.object(sys, 'argv', ['check', *options]), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit) as failure:
                    parse_check_arguments()
                self.assertEqual(failure.exception.code, 2)
