import hashlib
from pathlib import Path
import subprocess


def task_inventory(project: Path) -> dict[str, str | None]:
    paths = subprocess.check_output(['git', 'ls-files', '-co', '--exclude-standard', '-z'], cwd=project).decode().split('\0')
    return {name: hashlib.sha256((project / name).read_bytes()).hexdigest()
            if (project / name).is_file() else None for name in set(paths) if name}
