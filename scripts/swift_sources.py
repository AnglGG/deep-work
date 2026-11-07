"""Reject unowned sources and imports outside declared consumer interfaces."""
import re


def sources(project, name, module):
    directory = project / module['path']
    return sorted(p for p in directory.rglob('*.swift') if 'tests' not in p.relative_to(directory).parts) + [project / p for p in module['extraSources']]


def source_code(text):
    return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"', '', text)


# The shell's main window draws in Display P3, where a device colour space would be read as P3 and saturate on an
# sRGB display: production code names its colour space. The dial's glyph texture is raw coverage uploaded to Metal,
# and its image is device RGB only outside P3 windows, matched by Core Graphics.
DEVICE_COLOUR = re.compile(r'\bCGColorSpaceCreateDevice(?:RGB|Gray|CMYK)\b|\bdevice(?:Red|White|Cyan|Hue)\s*:|\.deviceRGB\b')
DEVICE_COLOUR_ALLOWED = {'native-swift/Session/UI/DialScreen.swift', 'native-swift/Session/UI/DialGraphics.swift'}


def validate_sources(project, modules):
    for path in (project / 'native-swift').rglob('*.swift'):
        owners = [(name, m) for name, m in modules.items() if path.is_relative_to(project / m['path'])]
        if len(owners) != 1: raise ValueError('Unowned or overlapping Swift source: ' + str(path))
        name, module = owners[0]
        relative = path.relative_to(project / module['path'])
        text = path.read_text()
        if relative.parts[0] == 'tests': continue
        # Strip comments/literals, then inspect every import (also same-line/modifier forms).
        code = source_code(text)
        imports = re.findall(r'\bimport\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)', code)
        for dependency in imports:
            if dependency not in module['dependencies'] + module['frameworks']:
                raise ValueError('Forbidden import ' + dependency + ': ' + str(path))
            if dependency in modules and module['kind'] != 'composition' and relative.parts[0] != 'interfaces':
                raise ValueError('Cross-domain import outside interfaces: ' + str(path))
        if '@testable' in code: raise ValueError('Production cannot import test internals')
        if DEVICE_COLOUR.search(code) and path.relative_to(project).as_posix() not in DEVICE_COLOUR_ALLOWED:
            raise ValueError('Device colour space in production (name sRGB or Display P3): ' + str(path))
