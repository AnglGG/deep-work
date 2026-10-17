import AppKit
@MainActor final class Fixture: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.regular)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:650),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        window.title="Deep Work — comprobación temporal"
        window.backgroundColor=NSColor(calibratedWhite:0.18,alpha:1)
        window.collectionBehavior=[.fullScreenPrimary]
        let label=NSTextField(labelWithString:"Comprobando Deep Work\nEsta ventana se cerrará automáticamente.")
        label.alignment = .center; label.textColor = .white; label.font = .systemFont(ofSize:20)
        label.frame=NSRect(x:80,y:240,width:740,height:100); window.contentView?.addSubview(label)
        window.center();window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4){self.window.toggleFullScreen(nil)}
        DispatchQueue.main.asyncAfter(deadline:.now()+65){NSApp.terminate(nil)}
    }
}
MainActor.assumeIsolated{let app=NSApplication.shared;let delegate=Fixture();app.delegate=delegate;withExtendedLifetime(delegate){app.run()}}
