"""Compile declared Swift modules, optionally one module and its owned harness."""
import argparse
from pathlib import Path
import platform
import subprocess
from swift_registry import load, ordered
from swift_sources import sources
from swift_harness_sources import harness_sources


def build(project, output, log=None, module=None, test=False, test_spec=None):
    project, output = Path(project), Path(output)
    modules = load(project)
    session_modules = [name for name, spec in modules.items() if spec['tests']['runner'] == 'session']
    selected = [module] if module else session_modules
    if module and test and modules[module]['tests']['runner'] == 'session': selected = session_modules
    harness_modules = selected if not module or modules[module]['tests']['runner'] == 'session' else [module]
    if test or module is None:
        specs = [test_spec] if test_spec else [modules[name]['tests'] for name in harness_modules]
        selected = [*selected, *(d for spec in specs for d in spec['dependencies'])]
    names = ordered(modules, selected)
    output.mkdir(parents=True, exist_ok=True)
    common = ['xcrun', 'swiftc', '-O', '-whole-module-optimization', '-target',
              platform.machine() + '-apple-macosx14.0', '-I', str(output), '-L', str(output)]
    if test or module is None: common.append('-enable-testing')
    for name in names:
        command = common + ['-emit-library', '-emit-module', '-module-name', name,
                            '-emit-module-path', str(output / (name + '.swiftmodule')),
                            '-Xlinker', '-install_name', '-Xlinker', '@rpath/lib' + name + '.dylib']
        command += ['-l' + dependency for dependency in modules[name]['dependencies']]
        command += [str(source) for source in sources(project, name, modules[name])]
        subprocess.run(command + ['-o', str(output / ('lib' + name + '.dylib'))], check=True, stdout=log, stderr=log)
    if module and not test: return output / ('lib' + module + '.dylib')
    harness = test_spec or modules[module]['tests'] if module else next(m['tests'] for m in modules.values() if m['tests']['runner'] == 'session')
    binary = output / ('NativeSession' if harness['runner'] == 'session' else module + 'Checks')
    command = common + ['-l' + name for name in names] + [
        '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
        '-Xlinker', '-rpath', '-Xlinker', str(output)]
    command += [str(path) for path in harness_sources(project / harness['harness'])]
    subprocess.run(command + ['-o', str(binary)], check=True, stdout=log, stderr=log)
    return binary


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    parser.add_argument('--module')
    parser.add_argument('--test', action='store_true')
    args = parser.parse_args()
    build(Path(__file__).resolve().parents[1], args.output, module=args.module, test=args.test)
