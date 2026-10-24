"""Swift transition ownership; isolated target cannot write legacy runtime state."""
MODULES = {
    'swift-session': {'owns': 'native-swift/Sessions', 'state': 'one active session and saved records per isolated composition',
        'public': 'SessionCommands, SessionsReading, SessionAudioControl, immutable snapshots',
        'consumers': ['swift-session-ui', 'swift-store', 'calendar', 'progress', 'sound', 'composition'],
        'quick': ['unit', 'swift-session'], 'integration': ['swift-session'], 'visual': ['swift-session']},
    'swift-store': {'owns': 'native-swift/Infrastructure', 'state': 'compatible envelope and atomic storage adapter',
        'public': 'CompatibleSessionStore / SessionStorage', 'consumers': ['swift-session', 'composition'],
        'quick': ['unit', 'swift-session'], 'integration': 'all', 'visual': ['swift-session']},
    'swift-session-ui': {'owns': 'native-swift/SessionUI', 'state': 'duration draft, pointer gesture, local focus only',
        'public': 'SessionScreen with commands/read ports', 'consumers': ['composition', 'verification'],
        'quick': ['unit', 'swift-session'], 'integration': ['swift-session'], 'visual': ['swift-session']},
    'swift-contracts': {'owns': 'native-swift/Contracts and Composition', 'state': 'value intents; no domain state',
        'public': 'calendar reconciliation, sound intent, shell status', 'consumers': ['calendar', 'sound', 'composition'],
        'quick': ['unit', 'swift-session'], 'integration': 'all', 'visual': ['swift-session']},
}
SURFACES = [
    ('native-swift/Sessions/*', 'swift-session', ['unit', 'swift-session'], ['swift-session'], ['swift-session']),
    ('native-swift/SessionUI/*', 'swift-session-ui', ['unit', 'swift-session'], ['swift-session'], ['swift-session']),
    ('native-swift/Infrastructure/*', 'swift-store', ['unit', 'swift-session'], 'all', ['swift-session']),
    ('native-swift/Contracts/*', 'swift-contracts', ['unit', 'swift-session'], 'all', ['swift-session']),
    ('native-swift/Composition/*', 'swift-contracts', ['unit', 'swift-session'], 'all', ['swift-session']),
    ('verification/swift/*', 'verification', ['unit', 'swift-session'], ['swift-session'], ['swift-session']),
]
