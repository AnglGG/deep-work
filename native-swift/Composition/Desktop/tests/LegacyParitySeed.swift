import Foundation

func legacySeed(_ state: [String: Any], events: [[String: Any]], now: Double) throws -> String {
    let document = String(data: try JSONSerialization.data(withJSONObject: state), encoding: .utf8)!
    let plans = String(data: try JSONSerialization.data(withJSONObject: events), encoding: .utf8)!
    return """
    const RealDate=Date;window.Date=class extends RealDate{constructor(...args){super(...(args.length?args:[\(now)]))}static now(){return \(now)}};
    window.__NATIVE_STATE__=\(document);window.parityEvents=\(plans);
    const reply=(name,value)=>setTimeout(()=>window.deepWork?.[name](value),0);
    window.webkit={messageHandlers:{
      store:{postMessage:()=>setTimeout(()=>window.dispatchEvent(new CustomEvent('storage-result',{detail:false})),0)},
      status:{postMessage:()=>{}},appearance:{postMessage:()=>{}},
      audio:{postMessage:()=>{}},
      calendar:{postMessage:m=>reply('calendarResult',{requestId:m.requestId,allowed:true,
        calendarID:'work',calendars:[{id:'work',title:'Trabajo',writable:true}],
        events:window.parityEvents,event:window.parityEvents[0]||null})}
    }};
    document.addEventListener('DOMContentLoaded',()=>{
      document.documentElement.classList.add('verify');
      const style=document.createElement('style');style.textContent='*{animation:none!important;transition:none!important}';document.head.append(style);
    });
    """
}
