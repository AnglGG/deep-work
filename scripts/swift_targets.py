"""Compile isolated Swift modules. No launch, installation or personal state access."""
from pathlib import Path
import platform
import subprocess
import sys


def build(project, output, log=None):
    project, output = Path(project), Path(output)
    output.mkdir(parents=True, exist_ok=True)
    common = ['xcrun', 'swiftc', '-O', '-whole-module-optimization', '-enable-testing', '-target',
              platform.machine() + '-apple-macosx14.0', '-I', str(output), '-L', str(output)]
    modules = [('Sessions', [], []), ('Contracts', [], []),
               ('Infrastructure', ['Sessions'], [project / 'native/State/StateStore.swift']),
               ('SessionUI', ['Sessions'], []),
               ('Composition', ['Sessions', 'Contracts', 'SessionUI'], [])]
    for name, dependencies, extra in modules:
        sources = sorted((project / 'native-swift' / name).rglob('*.swift')) + extra
        command = common + ['-emit-library', '-emit-module', '-module-name', name,
                            '-emit-module-path', str(output / (name + '.swiftmodule')),
                            '-Xlinker', '-install_name', '-Xlinker', '@rpath/lib' + name + '.dylib']
        command += ['-l' + dependency for dependency in dependencies]
        command += [str(source) for source in sources] + ['-o', str(output / ('lib' + name + '.dylib'))]
        subprocess.run(command, check=True, stdout=log, stderr=log)
    sources = sorted((project / 'verification/swift').glob('*.swift'))
    command = common + ['-lSessions', '-lInfrastructure', '-lSessionUI', '-lContracts', '-lComposition',
                        '-Xlinker', '-rpath', '-Xlinker', '@executable_path/../Frameworks',
                        '-Xlinker', '-rpath', '-Xlinker', str(output)]
    command += [str(source) for source in sources] + ['-o', str(output / 'NativeSession')]
    subprocess.run(command, check=True, stdout=log, stderr=log)
    return output / 'NativeSession'


if __name__ == '__main__':
    build(Path(__file__).resolve().parents[1], Path(sys.argv[1]))
