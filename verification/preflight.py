"""Traceable review of frozen inputs before expensive delivery verification.

A note is the reviewer's attestation, not proof that a model understood a diff.
Executed quick reports and referenced rendered artifacts are checked mechanically.
"""
import hashlib
import json
from pathlib import Path

from evidence import coverage_plan, green_reports
from groups import feedback_groups, VISUAL_GROUPS, affected_groups
from contracts import needs_visual_review
from record_review import record_review


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()




def valid_review(path, project, current, environment):
    try:
        data = json.loads(path.read_text())
        if not (data.get('schemaVersion') == 1 and data.get('project') == str(project.resolve())
                and data.get('inputHashes') == current and data.get('environment') == environment
                and data.get('diffReviewed') is True and data.get('note', '').strip()):
            return False
        required = feedback_groups(data['paths'])
        if data.get('quickGroups') != required or set(data.get('quickEvidence', {})) != set(required):
            return False
        reports = list(green_reports(project / 'verification/runtime', environment, current=current))
        plan = coverage_plan(current, reports)
        if set(required) & set(plan['missingGroups']):
            return False
        # The reports cited at review time must still be available and applicable.
        for group, report in data['quickEvidence'].items():
            observed = [row for row in reports if row[0].resolve() == Path(report).resolve()]
            if group in coverage_plan(current, observed)['missingGroups']:
                return False
        artifacts = data.get('visualEvidence', {})
        if needs_visual_review(data['paths']) and not artifacts:
            return False
        for name, evidence in artifacts.items():
            if file_hash(Path(name)) != evidence['sha256']:
                return False
            observed = [row for row in reports if row[0].resolve() == Path(evidence['summary']).resolve()]
            if evidence['group'] in coverage_plan(current, observed)['missingGroups']:
                return False
        return True
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return False


def require_review(project, current, environment, explicit=None):
    candidates = [explicit] if explicit else sorted((project / 'build/reviews').glob('*.json'), reverse=True)
    for path in candidates:
        if valid_review(path, project, current, environment):
            return path
    raise RuntimeError('Antes de la puerta costosa: ejecuta check.sh --quick, revisa diff y renders afectados, '
                       'y registra check.sh --record-review build/reviews/<tarea>.json --note "qué revisaste" '
                       '[--visual-evidence <png>]. No se han iniciado grupos costosos.')
