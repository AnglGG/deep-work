"""Group chains and conservative file impact rules; restore chains stay ordered."""
from fnmatch import fnmatch

GROUPS = {
    'unit': [],
    'core': [(name, '.', None) for name in ('smoke', 'restore', 'controls', 'restore-controls', 'background', 'progress', 'review', 'legacy-review-restore')],
    'appearance': [(name, theme if name == 'appearance' else theme + '/paused', theme) for theme in ('light', 'dark')
                   for name in ('appearance', 'paused-appearance')] +
                  [('simplify-appearance', f'matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('ready', 'session', 'close', 'history')] +
                  [('youtube-appearance', f'youtube-matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('playing', 'editing', 'error', 'ordered')],
    'premium-dial': [('premium-dial', 'premium-dial', None), ('premium-dial-restore', 'premium-dial', None)] +
                    [('premium-dial-appearance', f'dial-matrix/{theme}-{size}-{surface}', theme)
                     for theme in ('light', 'dark') for size in ('compact', 'normal')
                     for surface in ('ready', 'dragging', 'focus')],
    'stopwatch': [('stopwatch', 'stopwatch', None), ('stopwatch-restore', 'stopwatch', None),
                  ('stopwatch-recover-running', 'stopwatch', None)] +
                 [('stopwatch-appearance', f'stopwatch-matrix/{theme}-{size}-{surface}', theme)
                  for theme in ('light', 'dark') for size in ('compact', 'normal')
                  for surface in ('ready', 'running', 'hours', 'focus')],
    'audio': [('audio', 'audio', None)],
    'motion': [('motion', 'motion', None)],
    'music': [('music', 'music', None), ('music-restore', 'music', None)],
    'custom': [('custom-session', 'custom', None), ('custom-restore', 'custom', None)],
    'custom-ready': [('custom-ready', 'custom-ready', None)],
    'youtube': [('youtube', 'youtube', None), ('youtube-restore', 'youtube', None),
                ('youtube-controls', 'youtube-controls', None), ('youtube-controls-restore', 'youtube-controls', None)],
    'youtube-shuffle': [('youtube-shuffle', 'youtube-shuffle', None), ('youtube-shuffle-restore', 'youtube-shuffle', None)],
    'calendar': [('calendar', 'calendar', None), ('calendar-restore', 'calendar', None),
                 ('calendar-live', 'calendar-live-fake', None)] +
                [('calendar-appearance', f'calendar-{theme}-{size}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact')],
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
}

# Longest independent groups start early; unit remains first for quick feedback.
# Priorities affect jobs > 1 only, not the scenario or its assertion deadlines.
PARALLEL_PRIORITY = {'unit': 0, 'youtube-shuffle': 1, 'appearance': 2,
                     'youtube': 3, 'premium-dial': 4}

IMPACT_RULES = [
    ('web/session/duration-dial*', ['stopwatch', 'premium-dial', 'custom', 'custom-ready', 'motion', 'appearance']),
    ('web/session/*', ['stopwatch', 'core', 'premium-dial', 'custom', 'custom-ready', 'audio', 'music', 'youtube', 'youtube-shuffle', 'calendar', 'appearance', 'motion']),
    ('web/progress/*', ['core', 'calendar', 'appearance']),
    ('web/sound/*', ['audio', 'music', 'youtube', 'youtube-shuffle', 'appearance']),
    ('web/calendar/*', ['calendar', 'core', 'appearance']),
    ('web/style.css', ['stopwatch', 'appearance', 'premium-dial', 'motion', 'calendar', 'custom-ready']),
    ('native/Audio/*', ['audio', 'music', 'native-audio', 'core', 'custom']),
    ('native/YouTube/*', ['youtube', 'youtube-shuffle', 'native-policy', 'appearance']),
    ('native/Web/YouTubePlayer.swift', ['youtube', 'youtube-shuffle', 'appearance']),
    ('native/Calendar/*', ['calendar', 'native-policy', 'core']),
    ('native/Notch/*', ['stopwatch', 'notch-snapshots', 'core']),
    ('native/StatusBar/*', ['stopwatch', 'core', 'audio', 'music']),
    ('music/*', ['music', 'native-audio']),
]


def affected_groups(paths):
    selected = {'unit'}
    for path in paths:
        if path.startswith(('docs/', 'verification/runtime/')) or path in ('AGENTS.md', 'CLAUDE.md', 'README.md', 'DESIGN.md', 'verification/RESULTS.md'):
            continue
        if path.startswith('tests/'):
            continue
        if path.startswith('verification/'):
            matches = [group for group, chain in GROUPS.items()
                       if any(path == 'verification/' + name + '.js' for name, _, _ in chain)]
            if path == 'verification/native-audio.swift': matches = ['native-audio']
            if path == 'verification/native-policy.swift': matches = ['native-policy']
            if matches:
                selected.update(matches)
                continue
        matches = [groups for pattern, groups in IMPACT_RULES if fnmatch(path, pattern)]
        if matches:
            selected.update(group for groups in matches for group in groups)
        else:
            # Shared protocol/state/composition, harness and unknown files: full suite.
            selected.update(GROUPS)
    return [group for group in GROUPS if group in selected]
