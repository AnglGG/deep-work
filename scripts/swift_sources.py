"""Reject unowned sources and imports outside declared consumer interfaces."""
import re


def sources(project, name, module):
    directory = project / module['path']
    return sorted(p for p in directory.rglob('*.swift') if 'tests' not in p.relative_to(directory).parts) + [project / p for p in module['extraSources']]


def source_code(text):
    return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"', '', text)


def validate_sources(project, modules):
    for path in (project / 'native-swift').rglob('*.swift'):
        owners = [(name, m) for name, m in modules.items() if path.is_relative_to(project / m['path'])]
        if len(owners) != 1: raise ValueError('Unowned or overlapping Swift source: ' + str(path))
        name, module = owners[0]
        relative = path.relative_to(project / module['path'])
        if relative.parts[0] == 'tests': continue
        text = path.read_text()
        if len(text.splitlines()) > 100: raise ValueError('Swift source exceeds 100 lines: ' + str(path))
        # Strip comments/literals, then inspect every import (also same-line/modifier forms).
        code = source_code(text)
        imports = re.findall(r'\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)', code)
        for dependency in imports:
            if dependency not in module['dependencies'] + module['frameworks']:
                raise ValueError('Forbidden import ' + dependency + ': ' + str(path))
            if dependency in modules and module['kind'] != 'composition' and relative.parts[0] != 'interfaces':
                raise ValueError('Cross-domain import outside interfaces: ' + str(path))
        if '@testable' in code: raise ValueError('Production cannot import test internals')
