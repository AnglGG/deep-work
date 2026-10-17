import AppKit
import ApplicationServices
func attr(_ e:AXUIElement,_ name:String)->CFTypeRef?{var v:CFTypeRef?;AXUIElementCopyAttributeValue(e,name as CFString,&v);return v}
func walk(_ e:AXUIElement,_ depth:Int=0)->[[String:Any]]{
    guard depth<15 else{return []}
    var result=[[String:Any]]()
    let role=attr(e,kAXRoleAttribute) as? String ?? ""
    if role==kAXButtonRole {
        var item:[String:Any]=["role":role,"title":attr(e,kAXTitleAttribute) as? String ?? "","description":attr(e,kAXDescriptionAttribute) as? String ?? "","help":attr(e,kAXHelpAttribute) as? String ?? ""]
        if let p=attr(e,kAXPositionAttribute),let s=attr(e,kAXSizeAttribute),CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID(){var point=CGPoint.zero;var size=CGSize.zero;AXValueGetValue(unsafeBitCast(p,to:AXValue.self),.cgPoint,&point);AXValueGetValue(unsafeBitCast(s,to:AXValue.self),.cgSize,&size);item["x"]=point.x+size.width/2;item["y"]=point.y+size.height/2}
        result.append(item)
    }
    for child in (attr(e,kAXChildrenAttribute) as? [AXUIElement] ?? []){result+=walk(child,depth+1)}
    return result
}
let args=CommandLine.arguments
if args.count>2&&args[1]=="buttons"{let app=AXUIElementCreateApplication(Int32(args[2])!);var result=walk(app);for w in attr(app,kAXWindowsAttribute) as? [AXUIElement] ?? []{result+=walk(w)};print(String(data:try! JSONSerialization.data(withJSONObject:result),encoding:.utf8)!)}
if args.count>3&&(args[1]=="move"||args[1]=="click"){
    let point=CGPoint(x:Double(args[2])!,y:Double(args[3])!)
    CGEvent(mouseEventSource:nil,mouseType:.mouseMoved,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap)
    if args[1]=="click"{usleep(100000);CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap);usleep(80000);CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap)}
}
if args.count>1&&args[1]=="context"{let mouse=CGEvent(source:nil)!.location;print("{\"mouseX\":\(mouse.x),\"mouseY\":\(mouse.y),\"frontPID\":\(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0)}")}
if args.count>2&&args[1]=="restore-front"{NSRunningApplication(processIdentifier:Int32(args[2])!)?.activate(options:[.activateIgnoringOtherApps])}
if args.count>2&&args[1]=="fullscreen"{let app=AXUIElementCreateApplication(Int32(args[2])!);let values=(attr(app,kAXWindowsAttribute) as? [AXUIElement] ?? []).map{attr($0,"AXFullScreen") as? Bool ?? false};print(values.contains(true) ? "true":"false")}
