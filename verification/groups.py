"""Group chains and conservative file impact rules; restore chains stay ordered."""
from contracts import surface_contract

GROUPS = {
    'unit': [],
    'core': [(name, '.', None) for name in ('smoke', 'restore', 'controls', 'restore-controls', 'background', 'progress', 'review', 'legacy-review-restore')],
    'appearance': [(name, theme if name == 'appearance' else theme + '/paused', theme) for theme in ('light', 'dark')
                   for name in ('appearance', 'paused-appearance')] +
                  [('simplify-appearance', f'matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('ready', 'session', 'close', 'history', 'history-hover', 'history-objectives')],
    'youtube-appearance': [('youtube-appearance', f'youtube-matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('empty', 'playing', 'editing', 'error', 'ordered')],
    'appearance-choice': [(name, f'choice-{theme}', theme) for theme in ('light', 'dark') for name in ('appearance-choice', 'appearance-choice-restore')],
    'premium-dial': [('premium-dial', 'premium-dial', None), ('premium-dial-restore', 'premium-dial', None)],
    'dial-appearance': [('premium-dial-appearance', f'dial-matrix/{theme}-{size}-{surface}', theme)
                     for theme in ('light', 'dark') for size in ('compact', 'normal')
                     for surface in ('ready', 'dragging', 'focus', 'long', 'editing')],
    'stopwatch': [('stopwatch', 'stopwatch', None), ('stopwatch-restore', 'stopwatch', None),
                  ('stopwatch-recover-running', 'stopwatch', None)],
    'stopwatch-appearance': [('stopwatch-appearance', f'stopwatch-matrix/{theme}-{size}-{surface}', theme)
                  for theme in ('light', 'dark') for size in ('compact', 'normal')
                  for surface in ('ready', 'running', 'hours', 'focus', 'paused')],
    'audio': [('audio', 'audio', None)],
    'motion': [('motion', 'motion', None)],
    'music': [('music', 'music', None), ('music-restore', 'music', None)],
    'custom': [('custom-session', 'custom', None), ('custom-restore', 'custom', None)],
    'custom-ready': [('custom-ready', 'custom-ready', None)],
    'youtube-library': [('youtube-library', 'youtube-library', None)],
    'youtube': [('youtube', 'youtube', None), ('youtube-restore', 'youtube', None),
                ('youtube-controls', 'youtube-controls', None), ('youtube-controls-restore', 'youtube-controls', None)],
    'youtube-shuffle': [('youtube-shuffle', 'youtube-shuffle', None), ('youtube-shuffle-restore', 'youtube-shuffle', None)],
    'calendar': [('calendar-segments', 'calendar-segments', None), ('calendar', 'calendar', None),
                 ('calendar-restore', 'calendar', None), ('calendar-live', 'calendar-live-fake', None)],
    'calendar-planning': [('upcoming', 'upcoming', None), ('upcoming-restore', 'upcoming', None)],
    'calendar-appearance':
                [('planning-appearance', f'planning-{theme}-{size}', theme) for theme in ('light','dark') for size in ('normal','compact')] +
                [('schedule-appearance', f'schedule-{theme}-{surface}', theme) for theme,surface in [('light','day'),('dark','week'),('light','editor'),('light','readonly'),('dark','active'),('light','conflict')]] +
                [('agenda-appearance', f'agenda-{theme}-{size}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact')] +
                [('upcoming-appearance', f'upcoming-{theme}-{size}-{surface}-{interaction}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact') for surface in ('focus', 'meeting', 'focus-meeting', 'empty', 'music') for interaction in ('rest', 'keyboard')] +
                [('calendar-appearance', f'calendar-{theme}-{size}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact')],
    'session-ui': [('session-ui', '.', None)],
    'progress-ui': [('progress-ui', '.', None)],
    'sound-ui': [('sound-ui', '.', None)],
    'calendar-ui': [('calendar-ui', '.', None), ('schedule-ui', 'schedule-ui', None), ('planning-ui', 'planning', None), ('planning-restore', 'planning', None)],
    'native-audio': [],
    'native-policy': [],
    'notch-snapshots': [],
}

# These groups run alone: AVAudioPlayer uses the host output device even muted;
# calendar remains serial to keep its persistent permission/write fixture ordered.
SERIAL_GROUPS = {
    'stopwatch': 'persistent calendar fixture and session audio',
    'core': 'session commands exercise native audio',
    'audio': 'real AVAudioPlayer / shared host audio device',
    'music': 'real AVAudioPlayer / delegate completion',
    'custom': 'session commands exercise native audio',
    'native-audio': 'real AVAudioPlayer / shared host audio device',
    'calendar': 'persistent calendar fixture and session audio',
    'calendar-planning': 'planned-session commands exercise native audio',
    'calendar-appearance': 'existing visual scenarios start sessions and music',
}

# Longest independent groups start early; unit remains first for quick feedback.
# Priorities affect jobs > 1 only, not the scenario or its assertion deadlines.
PARALLEL_PRIORITY = {'unit': 0, 'youtube-shuffle': 1, 'appearance': 2,
                     'youtube': 3, 'premium-dial': 4}

QUICK_GROUPS = {'unit', 'session-ui', 'progress-ui', 'sound-ui', 'calendar-ui', 'youtube-library', 'custom-ready', 'native-policy'}
VISUAL_GROUPS = {'appearance', 'youtube-appearance', 'dial-appearance', 'stopwatch-appearance', 'calendar-appearance', 'appearance-choice', 'notch-snapshots'}


def feedback_groups(paths, visual=False):
    selected = {'unit'}
    for path in paths:
        selected.update(group for group in scenario_groups(path) if group in QUICK_GROUPS or visual and group in VISUAL_GROUPS)
        contract = surface_contract(path)
        if contract:
            selected.update(contract['quick'])
            if visual:
                selected.update(VISUAL_GROUPS if contract['integration'] == 'all' and contract['owner'] != 'verification' else contract['visual'])
    return [group for group in GROUPS if group in selected]


def scenario_groups(path):
    matches = [group for group, chain in GROUPS.items()
               if any(path == 'verification/' + name + '.js' for name, _, _ in chain)]
    if path == 'verification/native-audio.swift': return ['native-audio']
    if path == 'verification/native-policy.swift': return ['native-policy']
    return matches


def impact_details(paths):
    details = []
    for path in paths:
        if path.startswith(('docs/', 'verification/runtime/')) or path in ('AGENTS.md', 'CLAUDE.md', 'README.md', 'DESIGN.md', 'verification/RESULTS.md'):
            details.append({'path': path, 'rule': 'documentation', 'groups': ['unit']})
            continue
        if path.startswith('tests/'):
            details.append({'path': path, 'rule': 'unit tests', 'groups': ['unit']})
            continue
        if path.startswith('verification/'):
            matches = scenario_groups(path)
            if matches:
                details.append({'path': path, 'rule': 'verification scenario', 'groups': matches})
                continue
        contract = surface_contract(path)
        if contract:
            groups = list(GROUPS) if contract['integration'] == 'all' else list(dict.fromkeys(
                [*contract['quick'], *contract['integration'], *contract['visual']]))
            details.append({'path': path, 'rule': contract['pattern'], 'owner': contract['owner'], 'groups': groups})
        else:
            details.append({'path': path, 'rule': 'shared or unknown: full suite', 'owner': 'unknown', 'groups': list(GROUPS)})
    return details


def affected_groups(paths):
    selected = {'unit'}
    for detail in impact_details(paths):
        selected.update(detail['groups'])
    return [group for group in GROUPS if group in selected]
