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
    if group in TEST_GROUPS and TEST_GROUPS[group]['tests'] != test:
        raise ValueError('Conflicting Swift group: ' + group)
    TEST_GROUPS[group] = {'module': name, 'tests': test}


def consumer_groups(name, visited=None):
    visited = set() if visited is None else visited
    if name in visited: return set()
    visited.add(name)
    result = {REGISTRY[name]['tests']['group']}
    for consumer, module in REGISTRY.items():
        if name in module['dependencies']: result.update(consumer_groups(consumer, visited))
    return result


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
