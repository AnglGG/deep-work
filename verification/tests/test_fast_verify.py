"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
import importlib.util
import json
import fcntl
import os
import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from build_state import build_action, fingerprints
from groups import affected_groups
from runner import execute_groups, isolated_bundle, run, validate_report
from inputs import capture, inventory

spec = importlib.util.spec_from_file_location('fast_check', PROJECT / 'verification/check.py')
fast_check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fast_check)


class FastVerifyTests(unittest.TestCase):
    def test_isolated_bundle_is_background_only_before_signing_or_launch(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / 'source.app'
            (source / 'Contents').mkdir(parents=True)
            original = {'CFBundleIdentifier': 'local.angel.deepwork'}
            plist = source / 'Contents/Info.plist'
            plist.write_bytes(plistlib.dumps(original))
            calls = []
            def signed_background_bundle(*args, **kwargs):
                copied = plistlib.loads((Path(args[-1]) / 'Contents/Info.plist').read_bytes())
                self.assertIs(copied.get('LSBackgroundOnly'), True)
                self.assertNotEqual(copied['CFBundleIdentifier'], original['CFBundleIdentifier'])
                calls.append(args)
            target = root / 'appearance'
            target.mkdir()
            with patch('runner.run', side_effect=signed_background_bundle):
                binary = isolated_bundle(target, 'appearance', source)
            self.assertEqual(len(calls), 2)
            self.assertEqual(binary, target / 'Deep Work.app/Contents/MacOS/DeepWork')
            self.assertEqual(plistlib.loads(plist.read_bytes()), original)

    def test_fixed_theme_reports_are_checked_but_theme_switching_has_no_fixed_theme(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'appearance-choice.json'
            report = {'passed': True, 'checks': [{'name': 'switch preserves session', 'passed': True}],
                      'verification': {'becameActive': False}, 'menuBar': {'isVisible': False},
                      'nativeAudio': {'outputMuted': True, 'outputGain': 0}}
            path.write_text(json.dumps(report))
            self.assertEqual(validate_report(path, 'appearance-choice', 'light'), 1)
            report['theme'] = 'dark'; path.write_text(json.dumps(report))
            with self.assertRaises(AssertionError):
                validate_report(path, 'youtube-appearance', 'light')
            self.assertEqual(validate_report(path, 'youtube-appearance', 'dark'), 1)

    def test_specific_dial_rule_does_not_inherit_unrelated_audio_consumers(self):
        for name in ('duration-dial.js', 'duration-dial-view.js', 'dial-renderer.js'):
            groups = affected_groups(['web/session/' + name])
            self.assertIn('premium-dial', groups)
            self.assertIn('stopwatch', groups)
            self.assertNotIn('youtube-shuffle', groups)
            self.assertNotIn('native-audio', groups)

    def test_task_baseline_tracks_dirty_edits_new_deletions_and_restoration(self):
        before = {'already-dirty.js': 'old', 'removed.js': 'exists', 'unchanged.js': 'same'}
        after = {'already-dirty.js': 'new', 'new.js': 'new', 'unchanged.js': 'same'}
        self.assertEqual(fast_check.changes_since(before, after), ['already-dirty.js', 'new.js', 'removed.js'])
        self.assertEqual(fast_check.changes_since(before, dict(before)), [])

    def test_snapshot_runs_the_captured_script_after_worktree_edits(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / 'project'
            frozen = Path(directory) / 'snapshot'
            (root / 'verification').mkdir(parents=True)
            script = root / 'verification/probe.py'
            script.write_text('print("captured")')
            evidence = root / 'verification/RESULTS.md'
            evidence.write_text('previous run')
            before = capture(root, frozen)
            evidence.write_text('current run')
            self.assertEqual(inventory(root), before)
            self.assertFalse((frozen / 'verification/RESULTS.md').exists())
            script.write_text('raise RuntimeError("later edit")')
            (root / 'verification/new.py').write_text('new input')
            result = subprocess.check_output([sys.executable, str(frozen / 'verification/probe.py')], text=True)
            self.assertEqual(result.strip(), 'captured')
            self.assertEqual(inventory(frozen), before)
            self.assertNotEqual(inventory(root), before)

    def test_content_fingerprints_handle_web_native_deletion_and_same_mtime(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('native', 'web', 'music', 'scripts'): (root / name).mkdir()
            native = root / 'native/main.swift'
            native.write_text('original')
            web = root / 'web/main.js'
            web.write_text('original')
            before = fingerprints(root)
            self.assertEqual(build_action(before, before, True), 'reuse')
            original_stat = web.stat()
            web.write_text('changed')
            os.utime(web, ns=(original_stat.st_atime_ns, original_stat.st_mtime_ns))
            after_web = fingerprints(root)
            self.assertEqual(build_action(after_web, before, True), 'resources')
            native.write_text('changed')
            self.assertEqual(build_action(fingerprints(root), after_web, True), 'compile')
            native.unlink()
            self.assertEqual(build_action(fingerprints(root), after_web, True), 'compile')
            self.assertEqual(build_action(before, {}, True), 'compile')
            self.assertEqual(build_action(before, before, False), 'compile')

    def test_scoped_changes_and_shared_contract_fallback(self):
        self.assertEqual(affected_groups(['docs/TESTING.md']), ['unit'])
        self.assertEqual(affected_groups(['web/session/tests/session.test.js']), ['unit'])
        self.assertIn('premium-dial', affected_groups(['web/session/duration-dial-view.js']))
        self.assertIn('native-audio', affected_groups(['native/Audio/audio.swift']))
        for path in ['web/shared/protocol.js', 'native/Protocol/BridgeProtocol.swift', 'web/main.js', 'verification/runner.py', 'web/sound/tests/scenarios/youtube-stub.js', 'new-unknown-file']:
            self.assertIn('core', affected_groups([path]))
            self.assertIn('notch-snapshots', affected_groups([path]))
        self.assertEqual(affected_groups(['web/sound/tests/scenarios/youtube-restore.js']), ['unit', 'youtube'])

    def test_git_selection_includes_branch_index_worktree_deleted_and_untracked(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args): subprocess.run(['git', *args], cwd=root, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            git('init', '-b', 'main')
            git('config', 'user.name', 'Test')
            git('config', 'user.email', 'test@example.com')
            (root / 'deleted.js').write_text('old')
            (root / 'staged.js').write_text('old')
            git('add', '.')
            git('commit', '-m', 'base')
            git('switch', '-c', 'feature')
            (root / 'committed.js').write_text('branch')
            git('add', '.')
            git('commit', '-m', 'branch')
            (root / 'staged.js').write_text('new')
            git('add', '.')
            (root / 'deleted.js').unlink()
            (root / 'untracked.js').write_text('new')
            original = fast_check.PROJECT
            try:
                fast_check.PROJECT = root
                self.assertEqual(fast_check.changed_paths(), ['committed.js', 'deleted.js', 'staged.js', 'untracked.js'])
                self.assertEqual(fast_check.changed_paths(working_tree=True), ['deleted.js', 'staged.js', 'untracked.js'])
            finally:
                fast_check.PROJECT = original

    def test_parallel_overlap_and_serial_exclusion(self):
        rendezvous = threading.Barrier(2, timeout=3)
        active = set()
        lock = threading.Lock()
        def worker(group):
            with lock:
                if group == 'native-audio': self.assertEqual(active, set())
                active.add(group)
            if group != 'native-audio': rendezvous.wait()
            with lock: active.remove(group)
            return {'passed': True}
        results = execute_groups(['motion', 'youtube', 'native-audio'], 2, worker)
        self.assertEqual(len(results), 3)

    def test_unit_gate_finishes_before_parallel_jobs_and_stops_on_failure(self):
        order = []
        def worker(group):
            if group != 'unit': self.assertEqual(order[0], 'unit')
            order.append(group)
            return {'passed': True, 'checks': 1}
        result = execute_groups(['motion', 'unit', 'youtube'], 2, worker)
        self.assertEqual(order[0], 'unit')
        self.assertTrue(all(item['passed'] for item in result.values()))
        attempted = []
        def failure(group):
            attempted.append(group)
            return {'passed': False, 'checks': 0}
        result = execute_groups(['motion', 'unit', 'youtube'], 2, failure)
        self.assertEqual(attempted, ['unit'])
        self.assertEqual(result['youtube']['skipped'], 'Unit gate failed')

    def test_process_deadline_stops_hung_child(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            run(sys.executable, '-c', 'import time; time.sleep(60)', timeout=0.02)

    def test_running_verification_rejects_another_without_starting_tests(self):
        (PROJECT / 'build').mkdir(exist_ok=True)
        with (PROJECT / 'build/.verification-run.lock').open('w') as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                self.skipTest('El runner está usando este checkout; la suite congelada comprueba el lock sin competir.')
            result = subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), 'unit'],
                                    capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 1)
        self.assertIn('verificación en curso', result.stderr)
        self.assertNotIn('Evidencias:', result.stdout)

    def test_invalid_cli_options_fail_before_running(self):
        for args in [('missing-group',), ('--jobs', '0'), ('--repeat', '0')]:
            result = subprocess.run([sys.executable, str(PROJECT / 'verification/runner.py'), *args],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertNotIn('Evidencias:', result.stdout)

    def test_single_job_and_failed_results_remain_visible(self):
        order = []
        def worker(group):
            order.append(group)
            return {'passed': group != 'youtube'}
        result = execute_groups(['motion', 'youtube', 'native-audio'], 1, worker)
        self.assertEqual(order, ['motion', 'youtube', 'native-audio'])
        self.assertFalse(result['youtube']['passed'])
        self.assertTrue(result['native-audio']['passed'])


if __name__ == '__main__': unittest.main()
