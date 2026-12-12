"""Record reviewed inputs only with current feedback and visual evidence."""
from pathlib import Path
import hashlib
import json
from evidence import coverage_plan, green_reports
from groups import feedback_groups, VISUAL_GROUPS, affected_groups
from contracts import needs_visual_review
from inputs import inventory


def record_review(project: Path, destination: Path, paths: list[str], note: str, images: list[Path], environment: dict) -> dict:
    if not note.strip():
        raise RuntimeError('Describe qué revisaste; no se genera una revisión automática.')
    current = inventory(project)
    reports = list(green_reports(project / 'verification/runtime', environment, current=current))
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
        artifacts[str(image)] = {'sha256': hashlib.sha256(image.read_bytes()).hexdigest(), 'summary': str(report), 'group': group}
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

