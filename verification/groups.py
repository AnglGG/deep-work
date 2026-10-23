"""Group chains and conservative file impact rules; restore chains stay ordered."""
from fnmatch import fnmatch

GROUPS = {
    'unit': [],
    'core': [(name, '.', None) for name in ('smoke', 'restore', 'controls', 'restore-controls', 'background', 'progress', 'review', 'legacy-review-restore')],
    'appearance': [(name, theme if name == 'appearance' else theme + '/paused', theme) for theme in ('light', 'dark')
                   for name in ('appearance', 'paused-appearance')] +
                  [('simplify-appearance', f'matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('ready', 'session', 'close', 'history', 'history-hover', 'history-objectives')] +
                  [('youtube-appearance', f'youtube-matrix/{theme}-{size}-{surface}', theme)
                   for theme in ('light', 'dark') for size in ('compact', 'normal')
                   for surface in ('empty', 'playing', 'editing', 'error', 'ordered')],
    'appearance-choice': [(name, f'choice-{theme}', theme) for theme in ('light', 'dark') for name in ('appearance-choice', 'appearance-choice-restore')],
    'premium-dial': [('premium-dial', 'premium-dial', None), ('premium-dial-restore', 'premium-dial', None)] +
                    [('premium-dial-appearance', f'dial-matrix/{theme}-{size}-{surface}', theme)
                     for theme in ('light', 'dark') for size in ('compact', 'normal')
                     for surface in ('ready', 'dragging', 'focus', 'long', 'editing')],
    'stopwatch': [('stopwatch', 'stopwatch', None), ('stopwatch-restore', 'stopwatch', None),
                  ('stopwatch-recover-running', 'stopwatch', None)] +
                 [('stopwatch-appearance', f'stopwatch-matrix/{theme}-{size}-{surface}', theme)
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
    'calendar': [('calendar-segments', 'calendar-segments', None), ('calendar', 'calendar', None), ('calendar-restore', 'calendar', None),
                 ('calendar-live', 'calendar-live-fake', None),
                 ('upcoming', 'upcoming', None), ('upcoming-restore', 'upcoming', None)] +
                [('upcoming-appearance', f'upcoming-{theme}-{size}-{surface}-{interaction}', theme)
                 for theme in ('light', 'dark') for size in ('normal', 'compact') for surface in ('focus', 'meeting', 'focus-meeting', 'empty', 'music') for interaction in ('rest', 'keyboard')] +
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
    ('web/sound/youtube-library.css', ['youtube-library', 'youtube', 'appearance', 'motion']),
    ('web/sound/youtube-library-view.js', ['youtube-library', 'youtube', 'appearance']),
    ('web/sound/youtube-view.js', ['youtube-library', 'youtube', 'youtube-shuffle', 'appearance']),
    ('web/session/duration-dial*', ['stopwatch', 'premium-dial', 'custom', 'custom-ready', 'motion', 'appearance']),
    ('web/session/dial-renderer.js', ['stopwatch', 'premium-dial', 'custom', 'custom-ready', 'motion', 'appearance']),
    ('web/session/preparation-view.js', ['calendar', 'core', 'appearance', 'premium-dial', 'custom', 'custom-ready', 'stopwatch']),
    ('web/session/*', ['stopwatch', 'core', 'premium-dial', 'custom', 'custom-ready', 'audio', 'music', 'youtube', 'youtube-shuffle', 'calendar', 'appearance', 'motion']),
    ('web/progress/progress-view.js', ['core', 'appearance']),
    ('web/progress/progress.js', ['core', 'appearance']),
    ('web/progress/*', ['core', 'calendar', 'appearance']),
    ('web/sound/*', ['audio', 'music', 'youtube-library', 'youtube', 'youtube-shuffle', 'appearance']),
    ('web/calendar/*', ['calendar', 'core', 'appearance']),
    ('web/style.css', ['stopwatch', 'appearance', 'premium-dial', 'motion', 'calendar', 'custom-ready']),
    ('native/Playback/*', ['audio', 'music', 'native-audio', 'youtube', 'youtube-shuffle', 'core', 'custom']),
    ('native/Audio/*', ['audio', 'music', 'native-audio', 'core', 'custom']),
    ('native/YouTube/*', ['youtube', 'youtube-shuffle', 'native-policy', 'appearance']),
    ('native/Web/YouTubePlayer.swift', ['youtube', 'youtube-shuffle', 'appearance']),
    ('native/Calendar/*', ['calendar', 'native-policy', 'core']),
    ('native/Notch/*', ['stopwatch', 'notch-snapshots', 'core']),
    ('native/StatusBar/*', ['stopwatch', 'core', 'audio', 'music']),
    ('music/*', ['music', 'native-audio']),
]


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
            matches = [group for group, chain in GROUPS.items()
                       if any(path == 'verification/' + name + '.js' for name, _, _ in chain)]
            if path == 'verification/native-audio.swift': matches = ['native-audio']
            if path == 'verification/native-policy.swift': matches = ['native-policy']
            if matches:
                details.append({'path': path, 'rule': 'verification scenario', 'groups': matches})
                continue
        # Specific rules precede their domain fallback; do not union both.
        match = next(((pattern, groups) for pattern, groups in IMPACT_RULES if fnmatch(path, pattern)), None)
        details.append({'path': path, 'rule': match[0] if match else 'shared or unknown: full suite',
                        'groups': match[1] if match else list(GROUPS)})
    return details


def affected_groups(paths):
    selected = {'unit'}
    for detail in impact_details(paths):
        selected.update(detail['groups'])
    return [group for group in GROUPS if group in selected]
