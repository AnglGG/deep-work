"""Extra resource paths must not activate a crash-stage CLI in another harness."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'scripts'), str(PROJECT / 'verification')]
from swift_module_runner import run_swift_group


class HarnessArgumentsTests(unittest.TestCase):
    def test_crash_harness_receives_only_root_and_sound_owns_its_resource_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / 'fixture'
            (root / 'native-module.json').write_text(json.dumps({'passed': True,
                'checks': [{'name': 'fixture', 'passed': True}], 'verification': {'becameActive': False},
                'windowCountVisible': 0, 'nativeAudio': {'outputMuted': True}}))
            for group, expected in [('swift-integration', [str(binary), str(root)]),
                                    ('swift-sound-adapter', [str(binary), str(root), '--resources', str(PROJECT)])]:
                with patch('swift_module_runner.build', return_value=binary), patch('swift_module_runner.subprocess.run') as run:
                    self.assertEqual(run_swift_group(PROJECT, group, root, None), 1)
                self.assertEqual(run.call_args.args[0], expected)
