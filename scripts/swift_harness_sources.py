"""Find owned behavior tests without absorbing a nested independent harness."""
from pathlib import Path


def harness_sources(directory: Path) -> list[Path]:
    return sorted(path for path in directory.rglob('*.swift')
                  if not any((parent / 'main.swift').is_file()
                             for parent in path.parents
                             if parent != directory and parent.is_relative_to(directory)))
