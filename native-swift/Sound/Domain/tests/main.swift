import Foundation
import SoundDomain

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let checks = Checks()
var failure = ""
do {
    try MainActor.assumeIsolated {
    try test_shouldImportDistinctSources_whenInputContainsDuplicatesAndInvalidLinks(checks)
    try test_shouldPreserveTitle_whenRenameIsInvalid(checks)
    try test_shouldRetainLibrary_whenRemovalCannotPersist(checks)
    try test_shouldMergeUndo_whenLibraryHasLaterAdditions(checks)
    try test_shouldRetainConfirmedSource_whenConnectionFails(checks)
    try test_shouldKeepCurrentVideoOutOfBag_whenShuffleIsEnabled(checks)
    try test_shouldCaptureResumePosition_whenConnectionStarts(checks)
    try test_shouldClearPendingIntent_whenConnectionIsCancelled(checks)
    try test_shouldPublishEngineError_whenRefreshReceivesFailure(checks)
    try test_shouldRetainPendingSelection_whenSourcePersistenceFails(checks)
    try test_shouldCheckpointProgress_whenPlaybackAdvances(checks)
    try test_shouldRestoreOriginalPlaylistPosition_whenDuplicateIDsExist(checks)
    try test_shouldUseOriginalIndex_whenQueueDeduplicatesPlaylist(checks)
    try test_shouldStopWithExplanation_whenEveryVideoIsUnavailable(checks)
    try test_shouldKeepSelectedVideo_whenPlaylistReorders(checks)
    try test_shouldNotifyOnce_whenEngineCallsBackDuringPlayback(checks)
    try selectionIntentChecks(checks)
    let storage = MemorySettings(), engine = Player(), session = SessionControl()
    let sound = try SoundController(storage: storage, engine: engine, audioControl: session, permute: { $0 })
    try libraryChecks(sound, storage, engine, checks)
    try playbackChecks(sound, storage, engine, session, checks)
    try queueChecks(checks)
    try test_shouldReconcileMembership_whenPlaylistChanges(checks)
    try duplicatePlaylistChecks(checks)
    }
} catch { failure = String(describing: error) }
let report: [String: Any] = ["passed": failure.isEmpty, "checks": checks.values, "error": failure,
    "verification": ["becameActive": false, "observation": "Foundation-only; no AppKit or audio handles"],
    "windowCountVisible": 0, "nativeAudio": ["outputMuted": true, "engine": "offline fixture"]]
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    .write(to: root.appendingPathComponent("native-module.json"))
if !failure.isEmpty { fputs(failure + "\n", stderr); exit(1) }
