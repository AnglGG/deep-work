"""The state.json round trip only runs when a version is published: here, that it still finds the tools it is made of."""
from pathlib import Path
import sys
import unittest
from unittest import mock

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import state_roundtrip


class TestRoundTrip(unittest.TestCase):
    def test_it_can_build_both_versions(self):
        swift = state_roundtrip.tools(PROJECT)
        # Everything but the compiler itself; `autospec` refuses a call the real function would.
        with mock.patch.object(state_roundtrip, 'tools', return_value=swift), mock.patch.object(swift, 'build_modules', autospec=True) as build:
            _, names = state_roundtrip.libraries(PROJECT)
        build.assert_called_once()
        self.assertEqual(names[-1], 'Infrastructure')

    def test_its_probe_is_there(self):
        self.assertTrue((PROJECT / 'scripts/state_probe/main.swift').is_file())


if __name__ == '__main__': unittest.main()
