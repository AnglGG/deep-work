"""Reject unowned sources and imports outside declared consumer interfaces."""
import re


def sources(project, name, module):
    return sorted((project / 'native-swift' / name).rglob('*.swift')) + [project / p for p in module['extraSources']]


def validate_sources(project, modules):
    for path in (project / 'native-swift').rglob('*.swift'):
        relative = path.relative_to(project / 'native-swift')
        name = relative.parts[0]
        if name not in modules: raise ValueError('Unowned Swift source: ' + str(path))
        module = modules[name]
        text = path.read_text()
        if len(text.splitlines()) > 100: raise ValueError('Swift source exceeds 100 lines: ' + str(path))
        # Strip comments/literals, then inspect every import (also same-line/modifier forms).
        code = re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"', '', text)
        imports = re.findall(r'\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)', code)
        for dependency in imports:
            if dependency not in module['dependencies'] + module['frameworks']:
                raise ValueError('Forbidden import ' + dependency + ': ' + str(path))
            if dependency in modules and module['kind'] != 'composition' and relative.parts[1] != 'interfaces':
                raise ValueError('Cross-domain import outside interfaces: ' + str(path))
        if '@testable' in code: raise ValueError('Production cannot import test internals')
