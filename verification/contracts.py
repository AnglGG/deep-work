"""Module boundaries and their verification contracts; no runner-specific execution."""
from fnmatch import fnmatch
import swift_contracts
from legacy_contracts import MODULES as LEGACY_MODULES, SURFACES as LEGACY_SURFACES

MODULES = {**LEGACY_MODULES, **swift_contracts.MODULES}
SURFACES = swift_contracts.SURFACES + LEGACY_SURFACES


def surface_contract(path):
    # Deleted Swift files may have removed declarations; never assume private impact.
    if path.startswith('native-swift/') and path.endswith('.swift') and '/tests/' not in path and not (swift_contracts.PROJECT / path).is_file():
        for name, module in swift_contracts.REGISTRY.items():
            if path.startswith(module['path'] + '/'):
                groups = sorted(swift_contracts.consumer_groups(name))
                return {'pattern': 'removed or unknown Swift surface', 'owner': 'swift-' + name.lower(),
                        'quick': ['unit'] + groups, 'integration': 'all' if module['impact'] == 'all' else groups,
                        'visual': [g for g in groups if swift_contracts.TEST_GROUPS[g]['tests']['visual']]}
    for pattern, owner, quick, integration, visual in SURFACES:
        if fnmatch(path, pattern):
            return {'pattern': pattern, 'owner': owner, 'quick': quick, 'integration': integration, 'visual': visual}
    return None


def needs_visual_review(paths):
    return any((path.startswith(module['path'] + '/') and path.endswith('.swift')
                and '/tests/' not in path and module['kind'] == 'ui')
               for path in paths for module in swift_contracts.REGISTRY.values()) or any(
        path.startswith('web/') and '/tests/' not in path and
        (path == 'web/main.js' or path.endswith(('.css', '.html', '-view.js', 'dial-renderer.js')))
        for path in paths)
