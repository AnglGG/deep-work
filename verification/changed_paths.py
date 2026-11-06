from pathlib import Path
import subprocess


def changed_paths(project: Path, base: str = 'main', working_tree: bool = False) -> list[str]:
    def git(*args):
        return subprocess.check_output(['git', *args], cwd=project).decode().split('\0')
    # diff includes committed branch changes, index and unstaged edits; --no-renames
    # includes both sides of moves. Untracked source files matter too.
    paths = git('diff', '--no-renames', '--name-only', '-z', 'HEAD' if working_tree else base, '--')
    paths += git('ls-files', '--others', '--exclude-standard', '-z')
    return sorted(set(filter(None, paths)))
