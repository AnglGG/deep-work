// Only values represented by the panel invalidate its controls. Playback time stays in the engine.
struct SoundPresentation: Equatable {
    let snapshot: UISoundSnapshot
    let adding: Bool
    let reservesCompletionBand: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        let previousSnapshot = lhs.snapshot
        let currentSnapshot = rhs.snapshot
        let previousPlayback = previousSnapshot.playback
        let currentPlayback = currentSnapshot.playback
        return lhs.adding == rhs.adding && lhs.reservesCompletionBand == rhs.reservesCompletionBand
            && previousSnapshot.sound == currentSnapshot.sound && previousSnapshot.volume == currentSnapshot.volume && previousSnapshot.pauseSound == currentSnapshot.pauseSound
            && previousSnapshot.trackID == currentSnapshot.trackID && previousSnapshot.youtubeURL == currentSnapshot.youtubeURL && previousSnapshot.library == currentSnapshot.library
            && previousSnapshot.shuffle == currentSnapshot.shuffle && previousSnapshot.tracks == currentSnapshot.tracks && previousSnapshot.message == currentSnapshot.message && previousSnapshot.canUndo == currentSnapshot.canUndo
            && previousPlayback.sourceURL == currentPlayback.sourceURL && previousPlayback.connected == currentPlayback.connected && previousPlayback.loading == currentPlayback.loading
            && previousPlayback.playing == currentPlayback.playing && previousPlayback.title == currentPlayback.title && previousPlayback.trackID == currentPlayback.trackID
            && previousPlayback.error == currentPlayback.error && previousPlayback.errorCode == currentPlayback.errorCode
    }
}
