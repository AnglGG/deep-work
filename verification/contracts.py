"""Module boundaries and their verification contracts; no runner-specific execution."""
from fnmatch import fnmatch
import swift_contracts
# Owns/state/public/consumers describe actual boundaries; the selector consumes
# quick/integration/visual below instead of maintaining another impact map.
MODULES = {
    'session': {'owns': 'web/session/', 'state': 'active session, owned closed segment edits/removal/undo and preparation inputs',
                'public': 'session/segment actions (edit, undo) and session/preparation views', 'consumers': ['composition', 'progress', 'calendar', 'sound'],
                'quick': ['unit', 'session-ui'], 'integration': ['core', 'custom', 'custom-ready', 'premium-dial', 'stopwatch'],
                'visual': ['appearance', 'dial-appearance', 'stopwatch-appearance', 'motion']},
    'progress': {'owns': 'web/progress/', 'state': 'saved records, deletion and correction intents',
                 'public': 'progress rules/actions/view', 'consumers': ['composition', 'calendar'],
                 'quick': ['unit', 'progress-ui'], 'integration': ['core'], 'visual': ['appearance']},
    'calendar': {'owns': 'web/calendar/ and native/Calendar/', 'state': 'read selection, local calendarPlans commitments/priorities/explicit outcomes, independent query ranges, versioned edit/undo intents, sync status and external-event ledger',
                 'public': 'DayPlanning entries/update, CalendarHandling, occurrence CRUD/version/scope, calendar client/preparation and schedule controller/view contracts', 'consumers': ['composition', 'session', 'progress'],
                 'quick': ['unit', 'calendar-ui', 'native-policy'], 'integration': ['calendar', 'calendar-planning', 'core'],
                 'visual': ['calendar-appearance', 'appearance']},
    'sound': {'owns': 'web/sound/', 'state': 'sound preferences, playback intent and saved source library',
              'public': 'sound player/view and library actions', 'consumers': ['composition', 'session'],
              'quick': ['unit', 'sound-ui', 'youtube-library'], 'integration': ['audio', 'music', 'youtube', 'youtube-shuffle'],
              'visual': ['youtube-appearance', 'appearance']},
    'state': {'owns': 'web/state/ and native/State/', 'state': 'persistent document and scoped access ports',
              'public': 'store/access and StateStore', 'consumers': ['all modules'],
              'quick': ['unit'], 'integration': 'all', 'visual': []},
    'composition': {'owns': 'web/main.js, shared UI/protocol/styles, native/App, Web and Protocol',
                    'state': 'wiring, RuntimeClock timer/pulse lifecycle, transport and shared presentation contracts',
                    'public': 'RuntimeClock start/stop, WebBridge tick/tickIfRunning, deepWork bridge and composed domain ports', 'consumers': ['all modules'],
                    'quick': ['unit', 'session-ui', 'progress-ui', 'calendar-ui', 'sound-ui', 'youtube-library', 'native-policy'],
                    'integration': 'all', 'visual': []},
    'native-audio': {'owns': 'native/Audio/ and Playback/', 'state': 'native playback engines and provider coordination',
                     'public': 'typed AudioRequest/NativeStatus', 'consumers': ['session', 'sound', 'composition'],
                     'quick': ['unit', 'native-policy'], 'integration': ['audio', 'music', 'native-audio', 'youtube', 'youtube-shuffle', 'core', 'custom'],
                     'visual': []},
    'native-youtube': {'owns': 'native/YouTube/', 'state': 'YouTube queue and restored playback intent',
                       'public': 'YouTubePlayback and typed snapshots', 'consumers': ['native-audio', 'sound', 'composition'],
                       'quick': ['unit', 'native-policy'], 'integration': ['youtube', 'youtube-shuffle'], 'visual': ['youtube-appearance']},
    'native-status': {'owns': 'native/StatusBar/ and Notch/', 'state': 'derived native presentation',
                      'public': 'NativeStatus and command callbacks', 'consumers': ['composition', 'session', 'sound'],
                      'quick': ['unit'], 'integration': ['core', 'stopwatch', 'audio', 'music', 'notch-snapshots'], 'visual': []},
    'verification': {'owns': 'verification/ infrastructure, scripts/ and native/Verification/',
                     'state': 'isolated fixtures, snapshots, selection and evidence', 'public': 'check.sh / verify.sh',
                     'consumers': ['all modules'], 'quick': ['unit'], 'integration': 'all', 'visual': []},
}

# Specific surfaces precede module fallbacks. Integration/visual groups are real
# consumers, not a heuristic based on file count. Unknown paths stay conservative.
MODULES.update(swift_contracts.MODULES)

SURFACES = swift_contracts.SURFACES + [
    ('web/sound/tests/scenarios/youtube-stub.js', 'verification', ['unit'], 'all', []),
    ('verification/tests/*', 'verification', ['unit'], ['unit'], []),
    ('scripts/tests/swift_boundaries.py', 'verification', ['unit', 'swift-session'], ['unit', 'swift-session'], []),
    ('scripts/tests/swift_registry_smoke.py', 'verification', ['unit', 'swift-session'], ['unit', 'swift-session'], []),
    ('scripts/tests/swift_registry_fixture.py', 'verification', ['unit', 'swift-session'], ['unit', 'swift-session'], []),
    ('scripts/tests/*', 'verification', ['unit'], ['unit'], []),
    ('web/*/tests/*', 'verification', ['unit'], ['unit'], []),
    ("native-entry/*", "composition", ["unit", "swift-desktop"], "all", ["swift-desktop"]),
    ('scripts/deep-work-history.py', 'swift-desktopcomposition', ['unit', 'swift-desktop'], 'all', ['swift-desktop']),
    ('web/calendar/schedule*', 'calendar', ['unit', 'calendar-ui'], ['calendar', 'calendar-planning', 'core'], ['calendar-appearance']),
    ('web/session/segment-actions.js', 'session', ['unit', 'calendar-ui', 'session-ui'], ['calendar', 'core', 'calendar-planning'], ['calendar-appearance']),
    ('web/sound/youtube-library.css', 'sound', ['unit', 'youtube-library'], ['youtube'], ['youtube-appearance', 'motion']),
    ('web/sound/youtube-library-view.js', 'sound', ['unit', 'youtube-library'], ['youtube'], ['youtube-appearance']),
    ('web/sound/youtube-view.js', 'sound', ['unit', 'youtube-library'], ['youtube', 'youtube-shuffle'], ['youtube-appearance']),
    ('web/session/duration-dial*', 'session', ['unit', 'session-ui'], ['stopwatch', 'premium-dial', 'custom', 'custom-ready'], ['motion', 'appearance', 'dial-appearance', 'stopwatch-appearance']),
    ('web/session/dial-renderer.js', 'session', ['unit', 'session-ui'], ['stopwatch', 'premium-dial', 'custom', 'custom-ready'], ['motion', 'appearance', 'dial-appearance', 'stopwatch-appearance']),
    ('web/session/preparation-view.js', 'session', ['unit', 'session-ui', 'calendar-ui'], ['calendar-planning', 'core', 'premium-dial', 'custom', 'custom-ready', 'stopwatch'], ['appearance', 'calendar-appearance', 'dial-appearance', 'stopwatch-appearance']),
    ('web/session/*', 'session', ['unit', 'session-ui'], ['stopwatch', 'core', 'premium-dial', 'custom', 'custom-ready', 'audio', 'music', 'youtube', 'youtube-shuffle', 'calendar', 'calendar-planning'], ['appearance', 'youtube-appearance', 'motion', 'dial-appearance', 'stopwatch-appearance', 'calendar-appearance']),
    ('web/progress/progress-view.js', 'progress', ['unit', 'progress-ui'], ['core'], ['appearance']),
    ('web/progress/progress.js', 'progress', ['unit', 'progress-ui'], ['core'], ['appearance']),
    ('web/progress/*', 'progress', ['unit', 'progress-ui'], ['core', 'calendar', 'calendar-planning'], ['appearance', 'calendar-appearance']),
    ('web/sound/*', 'sound', ['unit', 'sound-ui', 'youtube-library'], ['audio', 'music', 'youtube', 'youtube-shuffle'], ['appearance', 'youtube-appearance']),
    ('web/calendar/calendar-view.js', 'calendar', ['unit', 'calendar-ui'], ['calendar', 'calendar-planning'], ['calendar-appearance']),
    ('web/calendar/*', 'calendar', ['unit', 'calendar-ui'], ['calendar', 'calendar-planning', 'core'], ['calendar-appearance', 'appearance']),
    ('web/style.css', 'composition', ['unit', 'session-ui', 'progress-ui', 'calendar-ui', 'sound-ui', 'youtube-library'], ['stopwatch', 'premium-dial', 'custom-ready'], ['appearance', 'youtube-appearance', 'dial-appearance', 'stopwatch-appearance', 'motion', 'calendar-appearance']),
    ('native/Playback/*', 'native-audio', ['unit', 'native-policy'], ['audio', 'music', 'native-audio', 'youtube', 'youtube-shuffle', 'core', 'custom'], []),
    ('native/Audio/*', 'native-audio', ['unit'], ['audio', 'music', 'native-audio', 'core', 'custom'], []),
    ('native/YouTube/*', 'native-youtube', ['unit', 'native-policy'], ['youtube', 'youtube-shuffle'], ['youtube-appearance']),
    ('native/Web/YouTubePlayer.swift', 'native-youtube', ['unit', 'native-policy'], ['youtube', 'youtube-shuffle'], ['youtube-appearance']),
    ('native/Calendar/*', 'calendar', ['unit', 'calendar-ui', 'native-policy'], ['calendar', 'calendar-planning', 'core'], ['calendar-appearance']),
    ('native/Notch/*', 'native-status', ['unit'], ['stopwatch', 'notch-snapshots', 'core'], []),
    ('native/StatusBar/*', 'native-status', ['unit'], ['stopwatch', 'core', 'audio', 'music'], []),
    ('music/*', 'native-audio', ['unit'], ['music', 'native-audio'], []),
    ('web/state/*', 'state', ['unit'], 'all', []),
    ('native/State/*', 'state', ['unit'], 'all', []),
    ('web/shared/*', 'composition', MODULES['composition']['quick'], 'all', []),
    ('web/main.js', 'composition', MODULES['composition']['quick'], 'all', []),
    ('web/index.html', 'composition', MODULES['composition']['quick'], 'all', []),
    ('native/App/*', 'composition', MODULES['composition']['quick'], 'all', []),
    ('native/Web/*', 'composition', MODULES['composition']['quick'], 'all', []),
    ('native/Protocol/*', 'composition', MODULES['composition']['quick'], 'all', []),
    ('native/Verification/*', 'verification', ['unit', 'native-policy'], 'all', []),
    ('scripts/*', 'verification', ['unit'], 'all', []),
    ('verification/*', 'verification', ['unit'], 'all', []),
]


def surface_contract(path):
    # Deleted Swift files may have removed declarations; never assume private impact.
    if path.startswith('native-swift/') and path.endswith('.swift') and '/tests/' not in path and not (swift_contracts.PROJECT / path).is_file():
        for name, module in swift_contracts.REGISTRY.items():
            if path.startswith(module['path'] + '/'):
                groups = sorted(swift_contracts.consumer_groups(name))
                return {'pattern': 'removed or unknown Swift surface', 'owner': 'swift-' + name.lower(),
                        'quick': ['unit'] + groups, 'integration': 'all' if module['impact'] == 'all' else groups,
                        'visual': [g for g in groups if swift_contracts.TEST_GROUPS[g]['tests']['visual']]}
    for pattern, owner, quick, integration, visual in SURFACES:
        if fnmatch(path, pattern):
            return {'pattern': pattern, 'owner': owner, 'quick': quick, 'integration': integration, 'visual': visual}
    return None


def needs_visual_review(paths):
    return any((path.startswith(module['path'] + '/') and path.endswith('.swift')
                and '/tests/' not in path and module['kind'] == 'ui')
               for path in paths for module in swift_contracts.REGISTRY.values()) or any(
        path.startswith('web/') and '/tests/' not in path and
        (path == 'web/main.js' or path.endswith(('.css', '.html', '-view.js', 'dial-renderer.js')))
        for path in paths)
