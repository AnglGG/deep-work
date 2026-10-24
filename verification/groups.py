"""Group chains and conservative file impact rules; restore chains stay ordered."""
from contracts import surface_contract

from group_manifest import GROUPS, SERIAL_GROUPS, PARALLEL_PRIORITY, QUICK_GROUPS, VISUAL_GROUPS


def feedback_groups(paths, visual=False):
    selected = {'unit'}
    for path in paths:
        selected.update(group for group in scenario_groups(path) if group in QUICK_GROUPS or visual and group in VISUAL_GROUPS)
        contract = surface_contract(path)
        if contract:
            selected.update(contract['quick'])
            if visual:
                selected.update(VISUAL_GROUPS if contract['integration'] == 'all' and contract['owner'] != 'verification' else contract['visual'])
    return [group for group in GROUPS if group in selected]


def scenario_groups(path):
    matches = [group for group, chain in GROUPS.items()
               if any(path == 'verification/' + name + '.js' for name, _, _ in chain)]
    if path == 'verification/native-audio.swift': return ['native-audio']
    if path == 'verification/native-policy.swift': return ['native-policy']
    return matches


def impact_details(paths):
    details = []
    for path in paths:
        if path.startswith(('docs/', 'verification/runtime/')) or path in ('AGENTS.md', 'CLAUDE.md', 'README.md', 'DESIGN.md', 'verification/RESULTS.md'):
            details.append({'path': path, 'rule': 'documentation', 'groups': ['unit']})
            continue
        if path.startswith('tests/'):
            details.append({'path': path, 'rule': 'unit tests', 'groups': ['unit']})
            continue
        if path.startswith('verification/'):
            matches = scenario_groups(path)
            if matches:
                details.append({'path': path, 'rule': 'verification scenario', 'groups': matches})
                continue
        contract = surface_contract(path)
        if contract:
            groups = list(GROUPS) if contract['integration'] == 'all' else list(dict.fromkeys(
                [*contract['quick'], *contract['integration'], *contract['visual']]))
            details.append({'path': path, 'rule': contract['pattern'], 'owner': contract['owner'], 'groups': groups})
        else:
            details.append({'path': path, 'rule': 'shared or unknown: full suite', 'owner': 'unknown', 'groups': list(GROUPS)})
    return details


def affected_groups(paths):
    selected = {'unit'}
    for detail in impact_details(paths):
        selected.update(detail['groups'])
    return [group for group in GROUPS if group in selected]
