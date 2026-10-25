"""Owned harnesses and their test-only links, separate from production dependencies."""
import re


def validate_tests(project, directory, primary):
    suites = primary.get('suites', [])
    if not isinstance(suites, list): raise ValueError('Invalid test suites')
    for test in [primary, *suites]:
        if test is not primary and 'suites' in test: raise ValueError('Nested test suites are unsupported')
        if set(test) - {'dependencies', 'suites'} != {'group', 'harness', 'runner', 'visual'} or test['runner'] not in ('session', 'module'):
            raise ValueError('Invalid module test contract')
        dependencies = test.setdefault('dependencies', [])
        if not isinstance(dependencies, list) or any(not isinstance(d, str) or not d for d in dependencies):
            raise ValueError('Invalid harness dependencies')
        owned = directory / 'tests'
        harness = project / test['harness']
        if not harness.is_relative_to(owned) or '..' in harness.parts or not (harness / 'main.swift').is_file():
            raise ValueError('Missing owned harness')
        if not re.fullmatch(r'swift-[a-z][a-z0-9-]*', test['group']) or type(test['visual']) is not bool:
            raise ValueError('Invalid test group')
