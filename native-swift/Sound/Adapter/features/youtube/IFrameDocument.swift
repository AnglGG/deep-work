import Foundation

extension IFramePlayback {
    static func html(id: String, list: Bool) -> String {
        let source = list ? "playerVars:{listType:'playlist',list:'\(id)',autoplay:0,controls:0,origin:'https://deepwork.local'}" :
            "videoId:'\(id)',playerVars:{autoplay:0,controls:0,origin:'https://deepwork.local'}"
        return """
        <!doctype html><meta name="viewport" content="width=device-width"><div id="player"></div>
        <script>var p=null,ready=false,identified=false,err=0,ended=false,want=false;
        function report(){if(!p)return;var d=p.getVideoData()||{};
        var id=d.video_id||'\(list ? "" : id)',playlist=p.getPlaylist()||[];identified=!!id||playlist.length>0;
        webkit.messageHandlers.status.postMessage({ready:ready,playing:p.getPlayerState()===1,
        time:p.getCurrentTime()||0,duration:p.getDuration()||0,id:id,title:d.title||'',
        playlist:playlist,ended:ended,errorCode:err,error:err?'YouTube: '+err:''});}
        function onYouTubeIframeAPIReady(){p=new YT.Player('player',{\(source),events:{
        onReady:function(){ready=true;p.setVolume(0);report()},
        onStateChange:function(e){ended=e.data===0;if(e.data===1&&!want)p.pauseVideo();report()},
        onError:function(e){err=e.data;report()},
        onAutoplayBlocked:function(){webkit.messageHandlers.status.postMessage({error:'YouTube ha bloqueado la reproducción. Reintenta la conexión.'})}}});}
        setInterval(report,500);setTimeout(function(){if(!ready||!identified){
        webkit.messageHandlers.status.postMessage({error:'No se pudo conectar con YouTube.'})}},18000);
        </script><script src="https://www.youtube.com/iframe_api"></script>
        """
    }
}
