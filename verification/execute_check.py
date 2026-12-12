"""Run frozen verification and certify only matching, fully covered inputs."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from inputs import inventory
from evidence import coverage_plan, green_reports


def execute_check(project: Path, plan: dict, *, jobs: int, current: dict, environment: dict, review: Path | None) -> None:
    (project / 'build').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='check-', dir=project / 'build') as directory:
        result_file = Path(directory) / 'result.json'
        subprocess.run([sys.executable, str(project / 'verification/runner.py'), '--jobs', str(jobs),
                        '--result-file', str(result_file), *plan['groups']], cwd=project, check=True)
        result = json.loads(result_file.read_text())
        report = json.loads(Path(result['summary']).read_text())
        if (not report['sourcesUnchanged'] or inventory(project) != report['inputHashes']
                or report['environment'] != environment):
            raise RuntimeError('Las entradas cambiaron durante la comprobación; revisa y ejecuta check de nuevo.')
        if plan.get('mode') != 'feedback':
            if current != report['inputHashes']:
                raise RuntimeError('Las entradas cambiaron después de seleccionar las pruebas; ejecuta check de nuevo.')
            remaining = coverage_plan(current, green_reports(project / 'verification/runtime', environment, current=current))
            if remaining['missingGroups']:
                raise RuntimeError('Falta evidencia para: ' + ', '.join(remaining['missingGroups']))
            receipt = {**remaining, 'deliveryReady': True, 'summary': result['summary'],
                       'inputHashes': current, 'executedGroups': plan['groups'], 'review': str(review) if review else None}
            Path(result['summary']).with_name('delivery.json').write_text(json.dumps(receipt, indent=2) + '\n')
            print('Entrega verificada por impacto: ' + result['summary'])
