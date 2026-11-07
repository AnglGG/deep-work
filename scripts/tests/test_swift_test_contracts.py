from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from swift_test_contracts import validate_tests


class TestContractsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.project = Path(temporary.name)
        self.directory = self.project / 'Module'
        harness = self.directory / 'tests'
        harness.mkdir(parents=True)
        (harness / 'main.swift').write_text('// main')
        (harness / 'WorkflowChecks.swift').write_text('func checkWorkflow() {}')
        (self.directory / 'Source.swift').write_text('func source() {}')
        self.contract = {'group': 'swift-fixture', 'harness': 'Module/tests',
                         'runner': 'module', 'visual': False}

    def test_owned_behavior_harness_needs_no_mirror_or_naming_template(self):
        validate_tests(self.project, self.directory, self.contract)

    def test_foreign_harness_and_unknown_fields_are_rejected(self):
        for field, value in [('harness', 'Other/tests'), ('mirrors', ['Source.swift']),
                             ('dependencies', [1]), ('visual', 'false')]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                validate_tests(self.project, self.directory, {**self.contract, field: value})

    def test_nested_suites_remain_rejected(self):
        nested = {**self.contract, 'suites': []}
        with self.assertRaisesRegex(ValueError, 'Nested'):
            validate_tests(self.project, self.directory, {**self.contract, 'suites': [nested]})
