"""Conservative verdicts for isolated Swift harnesses, independent of delivery."""
import subprocess
import time


# Only these parent assertions check the exit of a child with its own report.
CHILD_REPORTS = {
    'Independent process reloads edited history': 'native-restore.json',
    'Independent reopening finds deletion and replay despite omitted callback': 'native-durable-restore.json',
    'Independent reopening keeps cleared result and review draft empty': 'native-cleared-restore.json',
    'Separate process restores queue/session/settings': 'native-restore.json',
    'New process safely replays reconcile-before-ack and drains compensation': 'native-replay.json',
    'Separate restoration process exits successfully': 'native-restore.json',
}


class Unproven(Exception):
    """The experiment completed without demonstrating the requested outcome."""


def failed_check(output, green_names):
    from swift_module_runner import module_phases

    failed = []
    for prefix, report in module_phases(output):
        checks = report['checks']
        reference = [name for name in green_names if name.rpartition('::')[0] == prefix.removesuffix('::')]
        observed = [prefix + c['name'] for c in checks]
        if (any(type(c['passed']) is not bool for c in checks)
                or observed != reference[:len(checks)]):
            raise Unproven('Las comprobaciones difieren del control verde')
        errors = [c['name'] for c in checks if not c['passed']]
        if report['passed'] is True and not errors and observed == reference:
            continue
        if report['passed'] is not False or len(errors) != 1 or checks[-1]['passed']:
            raise Unproven('La fase no termina en una única comprobación fallida')
        name = errors[0]
        reason = report.get('error', '')
        if reason != name and not reason.startswith(f'Error Domain={name} Code='):
            raise Unproven(f'El error no identifica la comprobación esperada: {reason}')
        failed.append(prefix + name)
    if failed and failed[0] in CHILD_REPORTS:
        if len(failed) == 2 and failed[1].rpartition('::')[0] == CHILD_REPORTS[failed[0]]:
            return failed[1]
        raise Unproven('La salida del proceso secundario no identifica una única aserción fallida')
    if len(failed) != 1:
        raise Unproven(f'Se esperaba un único fallo, se observaron {failed}')
    return failed[0]


def expect_failure(run, output, expected, green_names):
    if not expected.strip() or green_names.count(expected) != 1:
        raise Unproven(f'La comprobación debe aparecer una sola vez en el control verde: {expected}')
    output.mkdir()
    try:
        run(output)
    except subprocess.CalledProcessError as error:
        if error.returncode != 1 or not (output / 'native-module.json').is_file():
            raise
        failed = failed_check(output, green_names)
        if failed != expected:
            raise Unproven(f'Se esperaba «{expected}», falló «{failed}»') from error
        return
    raise Unproven(f'La prueba también pasó con el defecto: {expected}')


def checked_candidate(run, green_names):
    """Compare a candidate failure to an already passing base, including timed runs."""
    def checked(directory):
        try:
            return run(directory)
        except subprocess.CalledProcessError as error:
            if error.returncode != 1 or not (directory / 'native-module.json').is_file():
                raise
            try:
                failed = failed_check(directory, green_names)
            except Unproven as exc:
                raise ValueError(f'No se pudo identificar la regresión: {exc}') from exc
            raise Unproven(f'Falló una comprobación que pasaba en la base: {failed}') from error
    return checked


def benchmark(runs, output, names, samples):
    """Exclude compilation, warm each binary first, balance launch order."""
    for index in range(6):
        order = ['base', 'current'] if index % 2 == 0 else ['current', 'base']
        pair = {}
        for label in order:
            directory = output / f'{label}-{index}'
            directory.mkdir()
            start = time.perf_counter_ns()
            observed = runs[label](directory)
            pair[label] = time.perf_counter_ns() - start
            if observed != names:
                raise Unproven('Cambió la lista de comprobaciones durante la medición')
        samples.append(pair)


def require_reduction(samples, target):
    """Compare every run, in integer nanoseconds. A noisy result is inconclusive."""
    if len(samples) != 6:
        raise ValueError('Faltan pares de medición')
    base = [pair['base'] for pair in samples]
    current = [pair['current'] for pair in samples]
    if any(min(series) <= 0 or 100 * max(series) > 135 * min(series) for series in (base, current)):
        raise ValueError('Serie no válida o con una dispersión superior al 35 %')
    if 100 * min(current) > (100 - target) * max(base):
        raise Unproven('Ni la combinación más favorable alcanza el objetivo')
    if 100 * max(current) > (100 - target) * min(base):
        raise ValueError('Las mediciones cruzan el umbral solicitado')


def mutate(project, sources, case):
    matches = [p for p in sources if p.relative_to(project).as_posix() == case['source']
               or p.name == case['source']]
    if len(matches) != 1 or not case['before'] or case['before'] == case['after']:
        raise ValueError(f'Mutación ambigua o vacía: {case}')
    path = matches[0]
    original = path.read_text()
    if original.count(case['before']) != 1:
        raise ValueError(f'La mutación debe coincidir una sola vez: {case}')
    path.write_text(original.replace(case['before'], case['after']))
    return path, original
