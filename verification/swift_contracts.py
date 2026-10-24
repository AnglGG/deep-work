"""Derive ownership and consumers from the same manifests used by swiftc."""
from pathlib import Path
import sys

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / 'scripts'))
from swift_registry import load

REGISTRY = load(PROJECT)
TEST_GROUPS = {}
for name, module in REGISTRY.items():
    test = module['tests']
    group = test['group']
    contract = {key: value for key, value in test.items() if key != 'dependencies'}
    if group in TEST_GROUPS and {key: value for key, value in TEST_GROUPS[group]['tests'].items()
                                if key != 'dependencies'} != contract:
        raise ValueError('Conflicting Swift group: ' + group)
    TEST_GROUPS[group] = {'module': name, 'tests': test}


def consumer_groups(name):
    affected, pending = set(), [name]
    while pending:
        provider = pending.pop()
        if provider in affected: continue
        affected.add(provider)
        pending.extend(consumer for consumer, module in REGISTRY.items()
                       if provider in module['dependencies'])
    # Test-only edges select harnesses, never downstream production consumers.
    return {module['tests']['group'] for consumer, module in REGISTRY.items()
            if consumer in affected or affected.intersection(module['tests']['dependencies'])}


MODULES, SURFACES = {}, []
for name, module in REGISTRY.items():
    owner = 'swift-' + name.lower()
    groups = sorted(consumer_groups(name))
    integration = 'all' if module['impact'] == 'all' else groups
    visual = [g for g in groups if TEST_GROUPS[g]['tests']['visual']]
    MODULES[owner] = {'owns': 'native-swift/' + name, 'state': module['state'],
        'public': module['api'], 'consumers': module['consumers'],
        'quick': ['unit'] + groups, 'integration': integration, 'visual': visual}
    SURFACES.append(('native-swift/' + name + '/*', owner, ['unit'] + groups, integration, visual))
    SURFACES.append((module['tests']['harness'] + '/*', 'verification', ['unit'] + groups, groups, visual))
