// Only values represented by the panel invalidate its controls. Playback time stays in the engine.
struct SoundPresentation: Equatable {
    let snapshot: UISoundSnapshot
    let adding: Bool
    let reservesCompletionBand: Bool

    static func == (lhs: Self, rhs: Self) -> Bool {
        let a = lhs.snapshot, b = rhs.snapshot
        let x = a.playback, y = b.playback
        return lhs.adding == rhs.adding && lhs.reservesCompletionBand == rhs.reservesCompletionBand
            && a.sound == b.sound && a.volume == b.volume && a.pauseSound == b.pauseSound
            && a.trackID == b.trackID && a.youtubeURL == b.youtubeURL && a.library == b.library
            && a.shuffle == b.shuffle && a.tracks == b.tracks && a.message == b.message && a.canUndo == b.canUndo
            && x.sourceURL == y.sourceURL && x.connected == y.connected && x.loading == y.loading
            && x.playing == y.playing && x.title == y.title && x.trackID == y.trackID
            && x.error == y.error && x.errorCode == y.errorCode
    }
}
