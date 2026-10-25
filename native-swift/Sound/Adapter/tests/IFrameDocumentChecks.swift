import Foundation
import JavaScriptCore
@testable import SoundAdapter

@MainActor func iframeDocumentChecks(_ checks: Checks) throws {
    let html = IFramePlayback.html(id: "aaaaaaaaaaa", list: false)
    let start = html.range(of: "<script>")!.upperBound
    let end = html.range(of: "</script>", range: start..<html.endIndex)!.lowerBound
    func context() -> JSContext {
        let context = JSContext()!
        context.evaluateScript("""
        var messages=[],timeout,handlers;
        var webkit={messageHandlers:{status:{postMessage:function(v){messages.push(v)}}}};
        function setInterval(){};function setTimeout(f){timeout=f};
        var YT={Player:function(_,o){handlers=o.events;this.getVideoData=function(){return {}};
        this.getPlayerState=function(){return 2};this.getCurrentTime=function(){return 0};
        this.getDuration=function(){return 0};this.getPlaylist=function(){return []};this.setVolume=function(){}}};
        """)
        context.evaluateScript(String(html[start..<end]))
        context.evaluateScript("onYouTubeIframeAPIReady()")
        return context
    }
    let early = context()
    early.evaluateScript("handlers.onError({data:153})")
    try checks.expect("IFrame errors before readiness reach native with their code",
        early.evaluateScript("messages.length>0 && messages[messages.length-1].errorCode===153")!.toBool())
    let single = context()
    single.evaluateScript("handlers.onReady()")
    try checks.expect("Single video readiness retains selected identity before metadata arrives",
        single.evaluateScript("messages[messages.length-1].id==='aaaaaaaaaaa'")!.toBool())
    let failedList = context()
    failedList.evaluateScript("handlers.onReady();identified=false;timeout()")
    try checks.expect("Readiness without a playable identity cannot wait forever",
        failedList.evaluateScript("messages[messages.length-1].error.length>0")!.toBool())
    let blocked = context()
    blocked.evaluateScript("handlers.onReady();if(handlers.onAutoplayBlocked)handlers.onAutoplayBlocked()")
    try checks.expect("Blocked scripted playback reports actionable failure",
        blocked.evaluateScript("messages[messages.length-1].error.indexOf('bloqueado')>=0")!.toBool())
}
