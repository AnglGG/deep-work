"""Installing when Ángel closes the app: never while it is open, and never over a newer install."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import install


def app(path, text):
    (path / 'Contents/MacOS').mkdir(parents=True)
    (path / 'Contents/MacOS/DeepWork').write_text(text)
    return path


class TestWhenClosed(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name).resolve()
        self.installed = app(self.root / 'Applications/Deep Work.app', 'old')
        self.candidate = app(self.root / 'build/Deep Work.app', 'new')
        real = install.subprocess.run

        def only_copies(command, **options):
            if command[0] in ('ditto', 'diff'): return real(command, **options)
            return mock.Mock(returncode=0, stdout='')

        for name, value in dict(INSTALLED=self.installed, BACKUPS=self.root / 'backups', STATE=self.root / 'state.json',
                                candidate_problems=lambda path: [], registered_copies=lambda: []).items():
            self.enterContext(mock.patch.object(install, name, value))
        self.enterContext(mock.patch.object(install.subprocess, 'run', only_copies))

    def open_for(self, *answers):
        return self.enterContext(mock.patch.object(install, 'running', side_effect=answers))

    def version(self):
        return (self.installed / 'Contents/MacOS/DeepWork').read_text()

    def test_it_waits_while_open_and_installs_what_it_was_given(self):
        self.open_for(True, True, False, False)
        seen = []

        def wait(seconds):
            seen.append(self.version())
            (self.candidate / 'Contents/MacOS/DeepWork').write_text('half built')

        install.install_when_closed(self.candidate, wait)
        self.assertEqual((seen, self.version()), (['old', 'old'], 'new'))

    def test_opened_again_during_the_copy_it_keeps_waiting(self):
        self.open_for(False, True, False, False)
        seen = []
        install.install_when_closed(self.candidate, lambda seconds: seen.append(self.version()))
        self.assertEqual((seen, self.version()), (['old'], 'new'))

    def test_another_install_meanwhile_is_not_overwritten(self):
        self.open_for(True, False, False)
        with self.assertRaises(install.InstallError):
            install.install_when_closed(self.candidate, lambda seconds: (self.installed / 'Contents/MacOS/DeepWork').write_text('newer'))
        self.assertEqual(self.version(), 'newer')


if __name__ == '__main__':
    unittest.main()
