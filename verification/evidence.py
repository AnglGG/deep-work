"""Reuse observed green groups only when no relevant verification input changed."""
import json
import platform
import subprocess
import sys
from pathlib import Path

from groups import GROUPS, impact_details


def changed_inputs(before, after):
    return sorted(path for path in before.keys() | after.keys() if before.get(path) != after.get(path))


def environment_signature():
    return {'os': platform.platform(), 'python': sys.version,
            'node': subprocess.check_output(['node', '--version'], text=True).strip(),
            'swift': subprocess.check_output(['xcrun', 'swiftc', '--version'], text=True, stderr=subprocess.STDOUT).strip()}


def green_reports(runtime, environment=None):
    for path in sorted(runtime.glob('*/summary.json'), reverse=True):
        try:
            report = json.loads(path.read_text())
            if not (report.get('snapshotUnchanged') is True
                    and isinstance(report.get('inputHashes'), dict) and report['inputHashes']
                    and report.get('attempts')):
                continue
            if environment is not None and report.get('environment') != environment:
                continue
            if not all(isinstance(key, str) and isinstance(value, str)
                       for key, value in report['inputHashes'].items()):
                continue
            # A summary flag alone cannot turn a failed/missing group into evidence.
            groups = {group for group in report.get('groups', []) if group in GROUPS
                      and all(attempt.get(group, {}).get('passed') is True
                              and attempt.get(group, {}).get('checks', 0) > 0
                              for attempt in report['attempts'])}
            if groups:
                yield path, report['inputHashes'], groups
        except (OSError, ValueError, TypeError, AttributeError):
            continue


def coverage_plan(current, reports):
    evidence, reasons = {}, {}
    for path, before, groups in reports:
        changes = changed_inputs(before, current)
        details = impact_details(changes)
        affected = {group for item in details for group in item['groups']}
        for group in groups:
            reasons.setdefault(group, [item['path'] for item in details if group in item['groups']])
            if group not in affected:
                evidence.setdefault(group, str(path))
        if set(evidence) == set(GROUPS):
            break
    missing = [group for group in GROUPS if group not in evidence]
    return {
        'mode': 'delivery-impact',
        'evidenceByGroup': {group: evidence[group] for group in GROUPS if group in evidence},
        'groups': [group for group in GROUPS if group == 'unit' or group in missing],
        'reusedGroups': {group: evidence[group] for group in GROUPS if group != 'unit' and group in evidence},
        'reasons': {group: reasons.get(group, ['no compatible green evidence']) for group in missing},
        'missingGroups': missing,
    }
