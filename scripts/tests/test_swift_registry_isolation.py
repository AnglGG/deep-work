"""Registry probes preserve existing fronts and their owned harnesses."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import swift_registry_fixture as fixtures

sys.path.insert(0, str(fixtures.PROJECT / 'scripts'))
sys.path.insert(0, str(fixtures.PROJECT / 'verification'))
from swift_registry import load
from swift_registry_smoke import validate_registry_extensions


def contents(root):
    return {str(path.relative_to(root)): path.read_bytes()
            for directory in ['native-swift', 'native-swift']
            for path in (root / directory).rglob('*') if path.is_file()}


class SwiftRegistryIsolationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.project = fixtures.fixture(self.root / 'project')
        # Simulate five landed fronts, plus a previous synthetic probe name.
        for name in ['SessionFeatures', 'HistoryUI', 'CalendarUI', 'SoundUI', 'ShellUI', 'RegistryFixture', 'RegistrySession']:
            fixtures.add_module(self.project, name)
        import shutil
        shutil.copytree(fixtures.PROJECT / 'scripts', self.project / 'scripts')
        for path in (fixtures.PROJECT / 'verification').glob('*.py'):
            shutil.copy2(path, self.project / 'verification' / path.name)
        self.original = contents(self.project)

    def test_fixture_copies_owned_harnesses_and_does_not_replace_existing_front(self):
        with patch.object(fixtures, 'PROJECT', self.project):
            clone = fixtures.fixture(self.root / 'clone')
        self.assertEqual(contents(clone), self.original)
        value = fixtures.add_module(clone)
        self.assertNotIn(value['name'], load(self.project))
        self.assertIn(value['name'], load(clone))
        cloned = contents(clone)
        self.assertEqual({key: cloned[key] for key in self.original}, self.original)
        self.assertEqual(contents(self.project), self.original)

    def test_smoke_preserves_fronts_and_checks_selection_with_real_registry(self):
        output = self.root / 'smoke'
        output.mkdir()
        with patch('swift_module_runner.run_swift_group', return_value=1) as run:
            self.assertEqual(validate_registry_extensions(self.project, output, None), 5)
        sandbox = output / 'extension-project'
        extended = contents(sandbox)
        self.assertEqual({key: extended[key] for key in self.original}, self.original)
        self.assertEqual(contents(self.project), self.original)
        modules = load(sandbox)
        groups = {module['tests']['group'] for name, module in modules.items()
                  if name not in load(self.project)}
        self.assertEqual(len(groups), 5)
        self.assertEqual({call.args[1] for call in run.call_args_list}, groups)
