"""Behavioral checks for freshness, impact selection and scheduling; no GUI."""
from pathlib import Path
import sys
import threading
import unittest

PROJECT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(PROJECT / 'verification'), str(PROJECT / 'scripts')]
from runner import execute_groups, isolated_bundle, run, validate_report

class TestGroupScheduling(unittest.TestCase):
    def test_shouldIsolateSerialGroups_whenParallelWorkersRun(self):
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

    def test_shouldStopWorkers_whenUnitGateFails(self):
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

    def test_shouldRetainFailures_whenRunningSerially(self):
        order = []
        def worker(group):
            order.append(group)
            return {'passed': group != 'youtube'}
        result = execute_groups(['motion', 'youtube', 'native-audio'], 1, worker)
        self.assertEqual(order, ['motion', 'youtube', 'native-audio'])
        self.assertFalse(result['youtube']['passed'])
        self.assertTrue(result['native-audio']['passed'])

