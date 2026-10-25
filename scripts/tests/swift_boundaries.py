"""Compiler check: consumer cannot construct internals or mutate a provider snapshot."""
import subprocess


def validate_compiler_boundary(project, modules, root, log):
    for name, source, expected in [
        ('internal', 'import Sessions\nlet _: ActiveSessions? = nil\n', "cannot find type 'ActiveSessions'"),
        ('write', 'import Sessions\nfunc bad(_ value: SessionRecord) { var copy = value; copy.elapsedMs = 4 }\n',
         "setter is inaccessible"),
    ]:
        path = root / (name + '.swift')
        path.write_text(source)
        result = subprocess.run(['xcrun', 'swiftc', '-typecheck', '-I', str(modules), str(path)],
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        log.write(result.stdout)
        assert result.returncode != 0 and expected in result.stdout, result.stdout
