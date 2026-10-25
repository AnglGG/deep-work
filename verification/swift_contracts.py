"""Derive ownership and consumers from the same manifests used by swiftc."""
from pathlib import Path
import sys

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / 'scripts'))
from swift_registry import load
from swift_sources import sources, source_code
import re

REGISTRY = load(PROJECT)
TEST_GROUPS = {}
for name, module in REGISTRY.items():
    for test in [module['tests'], *module['tests'].get('suites', [])]:
        if test['group'] in TEST_GROUPS: raise ValueError('Conflicting Swift group: ' + test['group'])
        TEST_GROUPS[test['group']] = {'module': name, 'tests': test}


def consumer_groups(name):
    affected, pending = set(), [name]
    while pending:
        provider = pending.pop()
        if provider in affected: continue
        affected.add(provider)
        pending.extend(consumer for consumer, module in REGISTRY.items()
                       if provider in module['dependencies'])
    # Test-only edges select harnesses, never downstream production consumers.
    return {test['group'] for consumer, module in REGISTRY.items()
            for test in [module['tests'], *module['tests'].get('suites', [])]
            if consumer in affected or affected.intersection(test['dependencies'])}


MODULES, SURFACES = {}, []
for name, module in REGISTRY.items():
    owner = 'swift-' + name.lower()
    local = [t['group'] for t in [module['tests'], *module['tests'].get('suites', [])]]
    consumers = sorted(consumer_groups(name))
    broad = 'all' if module['impact'] == 'all' else consumers
    visual = [g for g in consumers if TEST_GROUPS[g]['tests']['visual']]
    MODULES[owner] = {'owns': module['path'], 'state': module['state'],
        'public': module['api'], 'consumers': module['consumers'],
        'quick': ['unit'] + local, 'integration': broad, 'visual': visual}
    # Ordered by specificity: test inputs never acquire production edges.
    for test in [*module['tests'].get('suites', []), module['tests']]:
        groups = [test['group']]
        SURFACES.append((test['harness'] + '/*', owner, ['unit'] + groups, groups,
                         groups if test['visual'] else []))
    for surface in (module['path'] + '/' + module['api'] + '/*', module['path'] + '/module.json'):
        SURFACES.append((surface, owner, ['unit'] + consumers, broad, visual))
    # Public extensions may live with their feature implementation, outside api/.
    for path in sources(PROJECT, name, module):
        if re.search(r'\b(public|open)\b', source_code(path.read_text())):
            SURFACES.append((str(path.relative_to(PROJECT)), owner, ['unit'] + consumers, broad, visual))
    integration = 'all' if module['impact'] == 'all' else local
    SURFACES.append((module['path'] + '/*', owner, ['unit'] + local, integration,
                     [g for g in local if TEST_GROUPS[g]['tests']['visual']]))
