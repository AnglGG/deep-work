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
    // The same black under any appearance; «Aumentar contraste» is checked with the tokens' consumers.
    for appearance in [NSAppearance(named:.aqua)!,NSAppearance(named:.darkAqua)!]{
        var failure:Error?
        appearance.performAsCurrentDrawingAppearance{
            do{
                let p=PlannerPalette(),grounds=[p.background,p.soft,p.gap,p.runningGround]
                try checks.check("\(appearance.name.rawValue) black ground",luminance(p.background)==0)
                try checks.check("\(appearance.name.rawValue) ink and grey text 4.5:1 on every ground",grounds.allSatisfy{contrast(p.foreground,$0)>=4.5 && contrast(p.muted,$0)>=4.5} && contrast(p.warning,p.background)>=4.5)
                try checks.check("\(appearance.name.rawValue) pills and ▶ 4.5:1",contrast(p.foreground,p.pill)>=4.5 && contrast(p.onForeground,p.foreground)>=4.5 && contrast(p.startGlyph,p.startFill)>=4.5)
                try checks.check("\(appearance.name.rawValue) deadline flags",contrast(p.foreground,p.riskBackground)>=4.5 && contrast(p.deadlineRiskLine,p.riskBackground)>=3 && contrast(p.deadlineLine,p.background)>=3)
            }catch{failure=error}
        }
        if let failure{throw failure}
    }
    try checks.check("text on the sky 4.5:1 at any hour",stride(from:0.0,through:24,by:0.1).allSatisfy{contrast(PlannerPalette.ink(on:$0),PlannerPalette.sky($0))>=4.5})
    // Tokens live in one file: any other source naming a colour fails.
    let module=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    let sources=FileManager.default.enumerator(at:module,includingPropertiesForKeys:nil)!.compactMap{$0 as? URL}
        .filter{$0.pathExtension=="swift" && !$0.pathComponents.contains("tests") && $0.lastPathComponent != "PlannerPalette.swift"}
    let literal=try NSRegularExpression(pattern:#"NSColor\s*\(|NSColor\.(?!clear\b)[a-z]\w*|CGColor\s*\(|#colorLiteral"#)
    let offenders=try sources.filter{let text=try String(contentsOf:$0,encoding:.utf8);return literal.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil}
    try checks.check("module sources scanned",sources.count>=5)
    try checks.check("no colour literal outside the palette: \(offenders.map(\.lastPathComponent))",offenders.isEmpty)
}
