"""Capture verification inputs once; tests never read a changing worktree."""
import hashlib
import os
from pathlib import Path
import shutil

INPUT_DIRS = ('native', 'native-swift', 'native-entry', 'web', 'music', 'vendor', 'scripts', 'tests', 'verification', 'integrations')


def inventory(project: Path) -> dict[str, str]:
    result = {}
    for name in INPUT_DIRS:
        for directory, children, files in os.walk(project / name):
            children[:] = [child for child in children if child not in ('runtime', '__pycache__')]
            for filename in files:
                if filename == '.DS_Store':
                    continue
                path = Path(directory) / filename
                if path == project / 'verification/RESULTS.md':
                    continue  # Recording evidence is not a verification input.
                if path.is_file():
                    result[str(path.relative_to(project))] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


def capture(project: Path, destination: Path) -> dict[str, str]:
    before = inventory(project)
    for name in before:
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(project / name, target)
    if inventory(destination) != before or inventory(project) != before:
        raise RuntimeError('Las entradas cambiaron al capturarlas; termina de editar antes de verificar.')
    return before


def production_scripts(project):
    return [path for path in (project / 'web').rglob('*.js') if 'tests' not in path.relative_to(project).parts]
