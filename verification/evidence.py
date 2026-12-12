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


def green_reports(runtime, environment=None, *, current):
    """Newest first. A failed rerun supersedes older proof for the same group inputs."""
    blocked = set()
    for path in sorted(runtime.glob('*/summary.json'), reverse=True):
        try:
            report = json.loads(path.read_text())
            if report.get('pending') is True and 'inputHashes' not in report:
                # The input capture itself did not finish. Only the selection is known.
                blocked.update(report['groups'])
                continue
            if not isinstance(report.get('inputHashes'), dict) or not report['inputHashes']:
                return  # Without the inputs we cannot tell which earlier results still apply.
            if environment is not None and report.get('environment') != environment:
                continue
            if not all(isinstance(key, str) and isinstance(value, str)
                       for key, value in report['inputHashes'].items()):
                return
            attempts = report.get('attempts')
            if not isinstance(attempts, list):
                attempts = []
            complete = (report.get('snapshotUnchanged') is True and not report.get('pending') and attempts
                        and report.get('repetitions', len(attempts)) == len(attempts))
            selected = set(report['groups']).intersection(GROUPS)
            groups = set()
            for group in selected:
                results = [attempt.get(group) for attempt in attempts if isinstance(attempt, dict)]
                if complete and len(results) == len(attempts) and all(
                    isinstance(result, dict) and result.get('passed') is True
                    and type(result.get('checks')) is int and result['checks'] > 0
                    for result in results
                ):
                    groups.add(group)
            if selected - groups:
                changes = changed_inputs(report['inputHashes'], current)
                affected = {g for item in impact_details(changes) for g in item['groups']}
                blocked.update(selected - groups - affected)
            if groups - blocked:
                yield path, report['inputHashes'], groups - blocked
        except (OSError, ValueError, TypeError, AttributeError, KeyError):
            return  # A truncated summary must not reveal an older success.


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
