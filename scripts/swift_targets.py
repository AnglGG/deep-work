"""Modules of `native-swift/**/module.json` and their compiled libraries, reused while their inputs do not change.

A module is recompiled when its sources, the flags, the compiler or the *interface* of what it imports change: editing
the body of a function recompiles that module alone. The checks link libraries (`build/debug`); the app and the bench are a
single executable made of objects (`build/release`, `build/bench`): macOS validates the signature of each library it opens.
What one checkout compiled, the others copy from `~/Library/Caches/deep-work-swift-comun` (`DEEPWORK_SWIFT_CACHE`; `off` turns it
off): every path given to the compiler is relative to the project, so the same inputs have the same fingerprint anywhere.
"""
from concurrent.futures import ThreadPoolExecutor
import fcntl
import functools
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile
import time

JOBS = 3  # swiftc processes at once: this Mac has 16 GB and Ángel is using it.
OPTIMISED = {'PlannerUI'}  # Optimised in checks too: they time its 16 ms frames.
# Its name changes with the limit: in the folder before this one, `deep-work-swift`, any checkout not up to date drops all that is over its 2 GB.
SHARED = os.environ.get('DEEPWORK_SWIFT_CACHE') or str(Path.home() / 'Library/Caches/deep-work-swift-comun')
SHARED_BYTES = (2 if os.environ.get('CI') else 12) * 1024 ** 3  # GitHub sends it whole each time; here, with 2 it was full in six hours, and what was compiled in the afternoon was compiled again at night (24/12/2026).
TARGET = platform.machine() + '-apple-macosx27.0'
DEVICE_COLOUR = re.compile(r'\bCGColorSpaceCreateDevice(?:RGB|Gray|CMYK)\b|\bdevice(?:Red|White|Cyan|Hue)\s*:|\.deviceRGB\b')
IMPORT = re.compile(r'^\s*(?:@\w+\s+)*import\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?(\w+)', re.M)


def load(project):
    """Every module by name, with `path` and `suites` (group -> harness folder and its extra modules)."""
    modules = {}
    for path in sorted((Path(project) / 'native-swift').rglob('module.json')):
        value = json.loads(path.read_text())
        name = value['name']
        if name in modules: raise ValueError('Duplicate module: ' + name)
        value['path'] = path.parent
        value['suites'] = {test['group']: test for test in [value['tests'], *value['tests'].get('suites', [])]}
        modules[name] = value
    for name in modules: ordered(modules, [name])
    return modules


def ordered(modules, selected):
    """`selected` and everything they import, dependencies first."""
    result, visiting = [], []
    def visit(name):
        if name in result: return
        if name not in modules: raise ValueError('Unknown module: ' + name)
        if name in visiting: raise ValueError('Module cycle: ' + ' -> '.join([*visiting, name]))
        visiting.append(name)
        for dependency in modules[name]['dependencies']: visit(dependency)
        visiting.pop()
        result.append(name)
    for name in selected: visit(name)
    return result


def sources(module):
    """Product sources: everything under the module except `tests`."""
    return sorted(p for p in module['path'].rglob('*.swift') if 'tests' not in p.relative_to(module['path']).parts)


def harness_sources(folder):
    """A harness folder without the harnesses nested in it (folders with their own `main.swift`)."""
    folder = Path(folder)
    nested = [p.parent for p in folder.rglob('main.swift') if p.parent != folder]
    return sorted(p for p in folder.rglob('*.swift') if not any(p.is_relative_to(n) for n in nested))


def validate(name, module):
    """What the compiler does not catch: undeclared imports, UI in rules and device colour spaces."""
    declared = {*module['dependencies'], *module['frameworks']}
    if module['kind'] == 'rules' and set(module['frameworks']) - {'Foundation'}: raise ValueError(name + ': rules import only Foundation')
    for path in sources(module):
        code = re.sub(r'//[^\n]*', '', path.read_text())
        for used in IMPORT.findall(code):
            if used not in declared: raise ValueError(f'{path}: import {used} is not declared in {name}/module.json')
        if DEVICE_COLOUR.search(code): raise ValueError(f'{path}: name the colour space (sRGB or Display P3)')


@functools.lru_cache(maxsize=1)
def compiler():
    commands = (['swiftc', '--version'], ['--sdk', 'macosx', '--show-sdk-path'], ['--sdk', 'macosx', '--show-sdk-build-version'])
    return ''.join(subprocess.check_output(['xcrun', *command], text=True, stderr=subprocess.DEVNULL) for command in commands)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fingerprint(project, command, files, interfaces):
    """The compiler, its arguments, every source and what the imported modules show."""
    value = hashlib.sha256(json.dumps([compiler(), command]).encode())
    for path in [*files, *interfaces]: value.update(f'{path}\0{digest(project / path)}\0'.encode())
    return value.hexdigest()


def shared_copy(entry, folder):
    """Copies an entry whose files are all intact; anything else counts as absent."""
    try:
        files = json.loads((entry / 'files.json').read_text())
        if any(digest(entry / name) != value for name, value in files.items()): return False
        for name in files: shutil.copy2(entry / name, folder / name)
        os.utime(entry)
        return True
    except (OSError, ValueError): return False


def share(entry, products):
    """Publishes the products at once (a rename) and drops the least used entries over the limit."""
    draft = Path(tempfile.mkdtemp(prefix='.draft-', dir=entry.parent))
    for path in products: shutil.copy2(path, draft / path.name)
    (draft / 'files.json').write_text(json.dumps({path.name: digest(path) for path in products}))
    shutil.rmtree(entry, ignore_errors=True)
    draft.rename(entry)
    # Other modules are published and dropped meanwhile, each under its own lock: one that goes away is not there to count.
    entries = []
    for old in entry.parent.iterdir():
        try:
            if old.name.startswith('.draft-') and time.time() - old.stat().st_mtime < 3600: continue  # being written
            if old.is_dir(): entries.append((old.stat().st_mtime, sum(f.stat().st_size for f in old.iterdir()), old))
        except OSError: pass
    # Never more than a part of what is free: the disk is of whoever uses this Mac.
    total, limit = 0, min(SHARED_BYTES, shutil.disk_usage(entry.parent).free // 6)
    for _, size, old in sorted(entries, reverse=True):
        total += size
        if total > limit: shutil.rmtree(old, ignore_errors=True)


def compile_once(project, products, key, command, log=None):
    """Leaves `products` made with `key`: already here, copied from another checkout or compiled. True when it compiled."""
    target, stamp = products[0], products[0].with_name(products[0].name + '.key')
    if all(path.exists() for path in products) and stamp.exists() and stamp.read_text() == key: return False
    stamp.unlink(missing_ok=True)
    def compile_now():
        result = subprocess.run(command, cwd=project, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if log: log.write(result.stdout)
        if result.returncode:
            errors = [line for line in result.stdout.splitlines() if re.match(r'(\S.*: )?error: ', line)]
            raise RuntimeError('no compila ' + target.name + '\n' + '\n'.join(dict.fromkeys(errors) or [result.stdout[-3000:]]))
        stamp.write_text(key)
        return True
    if SHARED == 'off': return compile_now()
    entry = Path(SHARED) / key
    entry.parent.mkdir(parents=True, exist_ok=True)
    # Two checkouts that need the same module compile it once: the second waits here and copies.
    with (entry.parent / (target.name + '.lock')).open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if shared_copy(entry, target.parent):
            stamp.write_text(key)
            return False
        compile_now()
        share(entry, products)
    return True


def flags(release, name=None, testing=False):
    return ['-O' if release or name in OPTIMISED else '-Onone', '-whole-module-optimization', '-target', TARGET, *([] if release and not testing else ['-enable-testing'])]


def build_modules(project, names, release=False, log=None, testing=False):
    """Compiles `names` and what they import, independent modules at the same time. Returns the output folder.
    `testing`: optimised as the app but open to `@testable` (`scripts/bench.py`), in its own folder."""
    project = Path(project).resolve()
    modules = load(project)
    output = Path('build') / ('bench' if testing else 'release' if release else 'debug')  # Relative, as every path the compiler gets.
    (project / output).mkdir(parents=True, exist_ok=True)
    names = ordered(modules, names)
    def one(name):
        module = modules[name]
        validate(name, module)
        for dependency in module['dependencies']: jobs[dependency].result()
        imported = [n for n in ordered(modules, [name]) if n != name]
        files = [path.relative_to(project) for path in sources(module)]
        products = [output / (name + '.o' if release else 'lib' + name + '.dylib'), output / (name + '.swiftmodule')]
        kind = ['-emit-object', '-parse-as-library'] if release else ['-emit-library', '-L', str(output), *('-l' + n for n in module['dependencies']),
            '-Xlinker', '-install_name', '-Xlinker', '@rpath/' + products[0].name]
        command = ['xcrun', 'swiftc', *flags(release, name, testing), '-I', str(output), *kind, '-emit-module',
            '-module-name', name, '-emit-module-path', str(products[1]), *map(str, files), '-o', str(products[0])]
        key = fingerprint(project, command, files, [output / (n + '.swiftmodule') for n in imported])
        return compile_once(project, [project / path for path in products], key, command, log)
    jobs = {}
    # Dependencies are submitted first, so a job only ever waits for one that is running or done.
    with ThreadPoolExecutor(JOBS) as pool:
        for name in names: jobs[name] = pool.submit(one, name)
    for name in names: jobs[name].result()
    return project / output


def linking(output, names, release=False):
    """The arguments that put `names`, already in `output`, into an executable; released, only the code it can reach."""
    if release: return [*(str(output / (name + '.o')) for name in names), '-Xlinker', '-dead_strip']
    return ['-L', str(output), *('-l' + name for name in names), '-Xlinker', '-rpath', '-Xlinker', '@executable_path/..']


def build_harness(project, name, test, log=None, release=False):
    """The checks' executable of one suite, linked against the debug modules (`release`: the optimised ones, as the app, for the bench).
    Nothing it does reaches the screen (`scripts/sin_ventanas.m`), unless the suite says it `shows` its window."""
    project = Path(project).resolve()
    needed = ordered(load(project), [name, *test.get('dependencies', [])])
    output = build_modules(project, needed, release=release, log=log, testing=release).relative_to(project)
    files = [*(path.relative_to(project) for path in harness_sources(project / test['harness'])), Path('scripts/avance.swift')]
    binary = output / 'checks' / test['group']
    (project / binary).parent.mkdir(exist_ok=True)
    guard = [] if test.get('shows') else [output / 'checks' / 'sin_ventanas.o']
    if guard:
        source = Path('scripts/sin_ventanas.m')
        compiling = ['xcrun', 'clang', '-c', '-fobjc-arc', '-fmodules', '-Wall', '-Werror', '-target', TARGET, str(source), '-o', str(guard[0])]
        compile_once(project, [project / guard[0]], fingerprint(project, compiling, [source], []), compiling, log)
    command = ['xcrun', 'swiftc', *flags(release, testing=release), '-module-name', 'Checks', '-I', str(output),
         *linking(output, needed, release), *map(str, files), *map(str, guard), '-o', str(binary)]
    compile_once(project, [project / binary], fingerprint(project, command, [*files, *guard], [output / (n + '.swiftmodule') for n in needed]), command, log)
    return project / binary
