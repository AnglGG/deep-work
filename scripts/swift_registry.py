"""Small per-module Swift registry shared by compilation, contracts and verification."""
import json
from pathlib import Path
import re

FRAMEWORKS = {'Metal', 'Foundation', 'AppKit', 'SwiftUI', 'OpenGL', 'QuartzCore', 'AVFoundation', 'EventKit', 'WebKit', 'UniformTypeIdentifiers', 'Network', 'Security', 'Carbon', 'IOKit', 'notify'}
FIELDS = {'name', 'owner', 'state', 'api', 'consumers', 'dependencies', 'frameworks', 'extraSources', 'sources', 'tests', 'impact', 'kind'}


def ordered(modules, selected=None):
    result, visiting = [], set()
    def visit(name):
        if name not in modules: raise ValueError('Unknown dependency: ' + name)
        if name in visiting: raise ValueError('Swift dependency cycle: ' + name)
        if name in result: return
        visiting.add(name)
        for dependency in modules[name]['dependencies']: visit(dependency)
        visiting.remove(name)
        result.append(name)
    for name in selected if selected is not None else modules: visit(name)
    return result


def load(project):
    project = Path(project)
    modules = {}
    for path in sorted((project / 'native-swift').rglob('module.json')):
        value = json.loads(path.read_text())
        if set(value) != FIELDS:
            raise ValueError('Invalid module manifest: ' + str(path))
        name = value['name']
        if name in modules: raise ValueError('Duplicate module: ' + name)
        if not re.fullmatch(r'[A-Z][A-Za-z0-9]*', name): raise ValueError('Invalid module name')
        for field in ('owner', 'state', 'api'):
            if not isinstance(value[field], str) or not value[field].strip(): raise ValueError('Missing ' + field)
        for field in ('consumers', 'dependencies', 'frameworks', 'extraSources'):
            if not isinstance(value[field], list) or any(not isinstance(x, str) or not x for x in value[field]):
                raise ValueError('Invalid ' + field)
        if value['impact'] not in ('all', 'local') or value['kind'] not in ('rules', 'adapter', 'ui', 'composition'):
            raise ValueError('Invalid module policy')
        if not set(value['frameworks']) <= FRAMEWORKS: raise ValueError('Unknown framework')
        if value['kind'] == 'rules' and set(value['frameworks']) - {'Foundation'}:
            raise ValueError('Framework in rules module')
        if name in ('Infrastructure', 'Contracts', 'Composition') and value['impact'] != 'all':
            raise ValueError('Shared infrastructure requires broad impact')
        if value['sources'] != '**/*.swift': raise ValueError('Sources must stay inside the owned module')
        if not any('tests' not in p.relative_to(path.parent).parts for p in path.parent.rglob('*.swift')): raise ValueError('Module has no sources')
        api = path.parent / value['api']
        if value['api'] != 'apis/domain_to_domain' or not api.is_dir(): raise ValueError('Missing D2D API')
        for extra in value['extraSources']:
            if extra != 'native/State/StateStore.swift' or name != 'Infrastructure':
                raise ValueError('Unowned extra source: ' + extra)
        from swift_test_contracts import validate_tests
        validate_tests(project, path.parent, value['tests'])
        value['path'] = str(path.parent.relative_to(project))
        modules[name] = value
    for module in modules.values():
        if module['kind'] == 'rules' and any(modules.get(d, {}).get('kind') in ('adapter', 'ui', 'composition') for d in module['dependencies']):
            raise ValueError('Rules cannot depend on adapters or UI')
        if set(module['consumers']) - (set(modules) | {'verification'}): raise ValueError('Unknown consumer')
    ordered(modules)
    for name, module in modules.items():
        # Harnesses consume production libraries; they do not add production edges.
        for test in [module['tests'], *module['tests'].get('suites', [])]:
            ordered(modules, [name, *test['dependencies']])
    from swift_sources import validate_sources
    validate_sources(project, modules)
    return modules
