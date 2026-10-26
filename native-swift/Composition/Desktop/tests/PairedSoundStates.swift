import AppKit
import DesktopComposition
@testable import SoundUI

@MainActor func pairedSoundStates(_ app: DesktopApplication, _ engine: Engine, _ legacy: LegacyParityHost,
    _ root: URL, _ name: String, _ check: (String, Bool) throws -> Void) throws {
    for (state, playing, error) in [("playing", true, ""), ("error", false, "No se puede cargar esta lista.")] {
        engine.snapshot.playing = playing; engine.snapshot.error = error
        engine.onChange?(); app.sound.refresh()
        _ = try legacy.run("""
        deepWork.audioStatus({engine:'youtube',connected:true,playing:\(playing),playlistLoading:false,
          playlistURL:deepWork.state.settings.youtubeURL,playlist:['track-one','track-two'],
          playlistTitle:'Bandas sonoras para estudiar · Selección instrumental de cine',
          trackName:'The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963',
          error:'\(error)',playlistError:''});
        await new Promise(r=>setTimeout(r,60));return true;
        """)
        try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-sound-" + state + ".png"))
        if state == "error" {
            let panel = app.soundPanel
            try check(name + " Sound error preserves the full bounded library and separates feedback", panel.scroll.frame.height >= 64 && panel.scroll.frame.height <= (panel.bounds.height <= 560 ? 100 : 156)
                && panel.rows.frame.height == CGFloat(panel.libraryRows.count) * 64 && !panel.feedback.frame.intersects(panel.current.frame) && !panel.feedback.frame.intersects(panel.scroll.frame) && !panel.retry.frame.intersects(panel.volume.frame))
        }
        try legacy.capture(root.appendingPathComponent(name + "-legacy-sound-" + state + ".png"))
        let observed = try legacy.run("return {playing:deepWork.audio.playing,error:deepWork.audio.error};") as? [String: Any]
        try check(name + " paired Sound " + state + " uses identical playback state", observed?["playing"] as? Bool == playing && observed?["error"] as? String == error)
    }
    engine.snapshot.error = ""; engine.snapshot.playing = false; engine.onChange?()
}
