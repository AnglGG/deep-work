"""Resolve legacy comparison scenarios next to the domain that owns them."""
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
SCENARIOS = {}
for path in sorted((PROJECT / 'web').glob('*/tests/scenarios/*.js')):
    if path.stem in SCENARIOS: raise ValueError('Duplicate scenario: ' + path.stem)
    SCENARIOS[path.stem] = str(path.relative_to(PROJECT))


def scenario_path(name):
    return SCENARIOS[name]
