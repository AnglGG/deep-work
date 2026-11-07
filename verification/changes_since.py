

def changes_since(baseline: dict[str, str | None], current: dict[str, str | None]) -> list[str]:
    return sorted(name for name in baseline.keys() | current.keys() if baseline.get(name) != current.get(name))
