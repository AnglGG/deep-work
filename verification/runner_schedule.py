"""Verification runner responsibility extracted without changing scenario semantics."""
from concurrent.futures import ThreadPoolExecutor, as_completed
from groups import SERIAL_GROUPS, PARALLEL_PRIORITY
import runner as runtime

def execute_groups(selected, jobs, worker):
    results = {}
    # Measure the unit budget before this runner starts competing graphics/audio jobs.
    if 'unit' in selected:
        results['unit'] = worker('unit')
        if not results['unit']['passed']:
            return {group: results.get(group, {'passed': False, 'checks': 0,
                    'skipped': 'Unit gate failed', 'elapsedSeconds': 0}) for group in selected}
    # Serial groups never overlap any other group. Each restore chain is one job.
    parallel = [group for group in selected if group != 'unit' and group not in SERIAL_GROUPS]
    if jobs > 1:
        parallel.sort(key=lambda group: PARALLEL_PRIORITY.get(group, 5))
    with ThreadPoolExecutor(max_workers=jobs) as executor:
        pending = {executor.submit(worker, group): group for group in parallel}
        for future in as_completed(pending): results[pending[future]] = future.result()
    for group in selected:
        if group in SERIAL_GROUPS: results[group] = worker(group)
    return results
