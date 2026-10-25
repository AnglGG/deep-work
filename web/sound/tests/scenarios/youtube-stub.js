// Offline IFrame API double. Time advances from Date.now, never a hidden JS timer.
var YT={Player:function(id,options){
 this.playlist=Array.from({length:91},(_,i)=>'stubvideo'+String(i).padStart(2,'0'));
 if(options.videoId)this.playlist=[options.videoId];
 const list=options.playerVars.list;
 if(['PLprivate0000','PLempty00000'].includes(list))this.playlist=[];
 this.loadingDelay=650;
 let index=0,position=0,started=Date.now(),state=2,volume=20,loadingUntil=0;
 this.getCurrentTime=()=>position+(state===1?(Date.now()-started)/1000:0);
 this.playVideo=()=>{if(state!==1){started=Date.now();state=1;}};
 this.pauseVideo=()=>{position=this.getCurrentTime();state=2;};
 this.playVideoAt=i=>{index=i;position=0;started=Date.now();state=1;loadingUntil=Date.now()+this.loadingDelay;};
 this.getPlaylist=()=>this.playlist;
 this.end=()=>{position=this.getCurrentTime();state=0;options.events.onStateChange({data:0});};
 this.fail=code=>options.events.onError({data:code});
 this.nextVideo=()=>this.playVideoAt((index+1)%91);
 this.previousVideo=()=>this.playVideoAt((index+90)%91);
 this.seekTo=t=>{position=t;started=Date.now();};
 this.setVolume=v=>{volume=v;};this.getVolume=()=>volume;this.isMuted=()=>false;
 this.getPlayerState=()=>Date.now()<loadingUntil?3:state;this.getPlaylistIndex=()=>index;this.getDuration=()=>3600;
 this.getVideoData=()=>({title:'Banda sonora '+index,video_id:this.playlist[index]});
 if(list!=='PLoffline000')Promise.resolve().then(()=>options.events.onReady({target:this}));
}};
onYouTubeIframeAPIReady();
