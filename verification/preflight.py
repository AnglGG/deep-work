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
from inputs import inventory


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def record_review(project, destination, paths, note, images, environment):
    if not note.strip():
        raise RuntimeError('Describe qué revisaste; no se genera una revisión automática.')
    current = inventory(project)
    reports = list(green_reports(project / 'verification/runtime', environment))
    plan = coverage_plan(current, reports)
    required = feedback_groups(paths)
    missing = sorted(set(required) & set(plan['missingGroups']))
    if missing:
        raise RuntimeError('Falta feedback verde vigente: ' + ', '.join(missing) + '. Ejecuta check.sh --quick primero.')
    if needs_visual_review(paths) and not images:
        raise RuntimeError('El cambio de interfaz requiere una captura revisada de esta versión: --visual-evidence <png>.')
    artifacts = {}
    for image in images:
        image = image.resolve()
        if image.suffix.lower() != '.png' or not image.is_file() or not image.read_bytes().startswith(b'\x89PNG\r\n\x1a\n'):
            raise RuntimeError('Captura inexistente o formato no PNG: ' + str(image))
        valid = False
        for report, before, groups in reports:
            try:
                group = image.relative_to(report.parent.resolve()).parts[0]
            except ValueError:
                continue
            scoped = coverage_plan(current, [(report, before, groups)])
            if group in groups and group not in scoped['missingGroups'] and (group in required or group in VISUAL_GROUPS and group in affected_groups(paths)):
                valid = True
                break
        if not valid:
            raise RuntimeError('La captura no pertenece a un grupo verde vigente: ' + str(image))
        artifacts[str(image)] = {'sha256': file_hash(image), 'summary': str(report), 'group': group}
    data = {'schemaVersion': 1, 'project': str(project.resolve()), 'inputHashes': current,
            'environment': environment, 'paths': paths, 'note': note.strip(),
            'quickGroups': required, 'quickEvidence': {group: plan['evidenceByGroup'][group] for group in required},
            'visualEvidence': artifacts, 'diffReviewed': True}
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Unique paths prevent silently overwriting the record of a previous review.
    with destination.open('x') as output:
        json.dump(data, output, indent=2)
        output.write('\n')
    return data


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
        reports = list(green_reports(project / 'verification/runtime', environment))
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
