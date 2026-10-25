"""Scenario chains and execution constraints; selection lives in groups.py."""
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
    'swift-sound-adapter': 'real AVFoundation muted / shared host output device',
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

QUICK_GROUPS = {'unit', 'swift-session', 'session-ui', 'progress-ui', 'sound-ui', 'calendar-ui', 'youtube-library', 'custom-ready', 'native-policy'}
VISUAL_GROUPS = {'swift-session', 'appearance', 'youtube-appearance', 'dial-appearance', 'stopwatch-appearance', 'calendar-appearance', 'appearance-choice', 'notch-snapshots'}



# Per-module Swift harnesses extend the runner without modifying shared lists.
from swift_contracts import TEST_GROUPS
GROUPS.update({group: [] for group in TEST_GROUPS})
QUICK_GROUPS.update(TEST_GROUPS)
VISUAL_GROUPS.update(group for group, spec in TEST_GROUPS.items() if spec['tests']['visual'])
