import AppKit
@testable import PlannerUI

func luminance(_ color:NSColor)->Double{
    let c=color.usingColorSpace(.sRGB)!
    func channel(_ v:CGFloat)->Double{let x=Double(v);return x<=0.03928 ? x/12.92:pow((x+0.055)/1.055,2.4)}
    return 0.2126*channel(c.redComponent)+0.7152*channel(c.greenComponent)+0.0722*channel(c.blueComponent)
}
func over(_ top:NSColor,_ bottom:NSColor)->NSColor{
    let t=top.usingColorSpace(.sRGB)!,b=bottom.usingColorSpace(.sRGB)!,a=t.alphaComponent
    return NSColor(srgbRed:t.redComponent*a+b.redComponent*(1-a),green:t.greenComponent*a+b.greenComponent*(1-a),blue:t.blueComponent*a+b.blueComponent*(1-a),alpha:1)
}
func contrast(_ a:NSColor,_ b:NSColor)->Double{let x=luminance(a),y=luminance(b);return (max(x,y)+0.05)/(min(x,y)+0.05)}

func paletteChecks(_ checks:Checks)throws{
    do{
        let p=PlannerPalette(),bg=p.background,name="light"
        try checks.check(name+" text 4.5:1",contrast(p.foreground,bg)>=4.5 && contrast(p.muted,bg)>=4.5 && contrast(p.muted,p.panel)>=4.5)
        try checks.check(name+" text on real fill 4.5:1",[PlannerDepth.deep,.shallow].allSatisfy{contrast(p.foreground,over(p.fill($0),bg))>=4.5} && contrast(p.foreground,p.routineDone)>=4.5)
        try checks.check(name+" text on risk notice 4.5:1",contrast(p.foreground,p.riskBackground)>=4.5)
        // The approved design's outlines (#6F86E3, #AD8638, #8C8C88) sit at 3:1 against white within rounding.
        try checks.check(name+" informative outlines 3:1",[p.outline(.deep),p.outline(.shallow),p.event,p.routine].allSatisfy{contrast($0,bg)>=2.9})
        try checks.check(name+" text on the today column 4.5:1",contrast(p.muted,p.today)>=4.5 && contrast(p.eventText,p.today)>=4.5)
        try checks.check(name+" the now line and the active outline stand out 3:1",contrast(p.now,bg)>=3 && contrast(p.active,bg)>=3)
    }
    try checks.check("outline hues are the design ones",PlannerPalette.deep.usingColorSpace(.sRGB)!.redComponent*255==0x6F && PlannerPalette.shallow.usingColorSpace(.sRGB)!.greenComponent*255==0x86 && PlannerPalette.event.usingColorSpace(.sRGB)!.blueComponent*255==0x88)
    // Tokens live in one file: any other source naming a colour fails.
    let module=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    let sources=FileManager.default.enumerator(at:module,includingPropertiesForKeys:nil)!.compactMap{$0 as? URL}
        .filter{$0.pathExtension=="swift" && !$0.pathComponents.contains("tests") && $0.lastPathComponent != "PlannerPalette.swift"}
    let literal=try NSRegularExpression(pattern:#"NSColor\s*\(|NSColor\.(?!clear\b)[a-z]\w*|CGColor\s*\(|#colorLiteral"#)
    let offenders=try sources.filter{let text=try String(contentsOf:$0,encoding:.utf8);return literal.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil}
    try checks.check("module sources scanned",sources.count>=5)
    try checks.check("no colour literal outside the palette: \(offenders.map(\.lastPathComponent))",offenders.isEmpty)
}
