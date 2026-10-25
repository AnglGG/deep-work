import AppKit
import NativeApp
import DesktopComposition
import SoundDomain

@MainActor func pairedSoundHistory(_ app: DesktopApplication, _ runtime: NativeRuntime, _ engine: Engine,
    _ legacy: LegacyParityHost, _ clock: Clock, _ root: URL, _ name: String, _ check: (String, Bool) throws -> Void) throws {
    _ = try legacy.run("document.getElementById('progress-tab').click();await new Promise(r=>setTimeout(r,60));return true;")
    app.shell.navigate(.history)
    let nativeRecords = runtime.sessions.records()
    let observedRecords = try legacy.run("return deepWork.state.sessions.map(x=>({id:x.id,elapsedMs:x.elapsedMs,kind:x.kind,objective:x.objective}));") as! [[String: Any]]
    try check(name + " paired History uses identical records and time", observedRecords.count == nativeRecords.count && zip(observedRecords, nativeRecords).allSatisfy { item, record in item["id"] as? String == record.id && item["elapsedMs"] as? Double == record.elapsedMs && item["kind"] as? String == record.kind && item["objective"] as? String == record.objective })
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-history.png"))
    try legacy.capture(root.appendingPathComponent(name + "-legacy-history.png"))
    let geometry = try legacy.run("return Object.fromEntries(['chart','chart-labels','week-breakdown','objective-total','objective-period'].map(id=>{const e=document.getElementById(id);if(!e)return [id,null];const r=e.getBoundingClientRect();return [id,{x:r.x,y:r.y,width:r.width,height:r.height}]}));")
    try JSONSerialization.data(withJSONObject: geometry, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-history-geometry.json"))
    app.shell.navigate(.session)
    // Both renderers receive the same twelve sources, selected URL, track and pause state.
    for item in app.sound.snapshot.library { try app.sound.remove(item.id) }
    clock.now += 9000; app.session.pulse(); app.shell.refresh()
    try app.sound.add((0..<12).map { "https://youtube.com/playlist?list=PL123456789\($0)" }.joined(separator: " "))
    let title = "Bandas sonoras para estudiar · Selección instrumental de cine"
    try app.sound.rename("list:PL1234567890", title: title)
    try app.sound.choose(.youtube); try app.sound.selectSource("list:PL1234567890")
    engine.snapshot.title = "The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963"
    engine.snapshot.playlistTitle = title; engine.snapshot.playing = false
    engine.snapshot.playlist = ["track-one", "track-two"]; engine.snapshot.trackID = "track-one"
    engine.onChange?(); app.sound.clearMessage(); app.sound.refresh()
    let library = try JSONSerialization.jsonObject(with: JSONEncoder().encode(app.sound.snapshot.library))
    let encoded = String(data: try JSONSerialization.data(withJSONObject: library), encoding: .utf8)!
    let setup = """
    document.getElementById('session-tab').click();
    deepWork.state.settings.youtubeLibrary=\(encoded);
    deepWork.state.settings.youtubeURL='https://www.youtube.com/playlist?list=PL1234567890';
    document.querySelector('[data-sound=youtube]').click();
    deepWork.audioStatus({engine:'youtube',connected:true,playing:false,playlistLoading:false,
      playlist:['track-one','track-two'],playlistURL:deepWork.state.settings.youtubeURL,playlistTitle:'\(title)',
      trackName:'The Theory of Everything — Jóhann Jóhannsson · Cambridge, 1963',error:'',playlistError:''});
    document.getElementById('sound-menu').open=true;
    await new Promise(r=>setTimeout(r,60));return true;
    """
    _ = try legacy.run(setup)
    find("♪ Música      ⌄", in: app.shell.view)!.performClick(nil)
    try snapshot(app.shell.view, root.appendingPathComponent(name + "-paired-sound.png"))
    try legacy.capture(root.appendingPathComponent(name + "-legacy-sound.png"))
    let observed = try legacy.run("return {library:deepWork.state.settings.youtubeLibrary.map(x=>[x.id,x.title]),url:deepWork.state.settings.youtubeURL};") as! [String: Any]
    try check(name + " Sound reference contains the same twelve titles and selected source", (observed["library"] as? [[String]]) == app.sound.snapshot.library.map { [$0.id, $0.title] } && observed["url"] as? String == app.sound.snapshot.youtubeURL)
    try JSONSerialization.data(withJSONObject: observed, options: [.prettyPrinted, .sortedKeys])
        .write(to: root.appendingPathComponent(name + "-paired-sound-data.json"))
    try pairedSoundStates(app, engine, legacy, root, name, check)
    app.soundPanel.cancelOperation(nil)
    try app.sound.choose(.silent)
}
