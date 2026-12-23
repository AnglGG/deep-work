// Va dentro de todos los ejecutables de prueba (`build_harness`). Se ejecutan en el Mac mientras alguien lo usa: ninguno puede
// abrir un menú, una hoja, un panel o una ventana de verdad, ni quedarse esperando. Si uno lo intenta, termina en ese momento
// con el código 97 y dice desde dónde. Si pasa CHECKS_LIMIT segundos sin avanzar ninguna comprobación (90 si no se dice; 0, sin
// tope), también se cierra: `avance.swift` vuelve a contar en cada una.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <execinfo.h>

static void refuse(NSString *what) {
    fprintf(stderr, "✗ la prueba intentó abrir %s en la pantalla\n", what.UTF8String);
    void *stack[40];
    backtrace_symbols_fd(stack, backtrace(stack, 40), STDERR_FILENO);
    _exit(97);
}

static void forbid(Class owner, SEL selector, NSString *what) {
    Method method = class_getInstanceMethod(owner, selector);
    // Añadido a la propia clase: si lo hereda, la de arriba se queda como estaba.
    if (method) class_replaceMethod(owner, selector, imp_implementationWithBlock(^(id self) { refuse(what); }), method_getTypeEncoding(method));
}

// Poner una ventana delante o detrás la enseña; quitarla (`orderOut`) pasa por el mismo sitio y sí se puede.
static void forbidShowing(void) {
    SEL order = @selector(orderWindow:relativeTo:), visible = @selector(setIsVisible:);
    void (*move)(id, SEL, NSWindowOrderingMode, NSInteger) = (void *)class_getMethodImplementation(NSWindow.class, order);
    void (*show)(id, SEL, BOOL) = (void *)class_getMethodImplementation(NSWindow.class, visible);
    method_setImplementation(class_getInstanceMethod(NSWindow.class, order), imp_implementationWithBlock(^(id self, NSWindowOrderingMode place, NSInteger other) {
        if (place != NSWindowOut) refuse(@"una ventana");
        move(self, order, place, other);
    }));
    method_setImplementation(class_getInstanceMethod(NSWindow.class, visible), imp_implementationWithBlock(^(id self, BOOL on) {
        if (on) refuse(@"una ventana");
        show(self, visible, on);
    }));
}

__attribute__((constructor)) static void install(void) {
    const char *asked = getenv("CHECKS_LIMIT");
    unsigned limit = asked ? (unsigned)atoi(asked) : 90;
    if (limit) alarm(limit);
    @autoreleasepool {
        // Cualquier menú, lo abra quien lo abra (`popUp`, un botón, un desplegable).
        [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { refuse(@"un menú"); }];
        forbid(NSMenu.class, @selector(popUpMenuPositioningItem:atLocation:inView:), @"un menú");
        forbid(object_getClass(NSMenu.class), @selector(popUpContextMenu:withEvent:forView:), @"un menú");
        forbid(NSPopover.class, @selector(showRelativeToRect:ofView:preferredEdge:), @"un globo");
        for (NSString *name in @[@"makeKeyAndOrderFront:", @"orderFront:", @"orderFrontRegardless", @"orderBack:"])
            forbid(NSWindow.class, NSSelectorFromString(name), @"una ventana");
        forbid(NSWindow.class, @selector(beginSheet:completionHandler:), @"una hoja");
        forbid(NSWindow.class, @selector(beginCriticalSheet:completionHandler:), @"una hoja");
        forbid(NSAlert.class, @selector(runModal), @"un aviso");
        forbid(NSAlert.class, @selector(beginSheetModalForWindow:completionHandler:), @"un aviso");
        for (Class panel in @[NSSavePanel.class, NSOpenPanel.class]) {
            forbid(panel, @selector(runModal), @"un panel de archivos");
            forbid(panel, @selector(beginWithCompletionHandler:), @"un panel de archivos");
        }
        forbid(NSApplication.class, @selector(runModalForWindow:), @"un panel");
        forbid(NSApplication.class, @selector(beginModalSessionForWindow:), @"un panel");
        forbid(NSApplication.class, @selector(activateIgnoringOtherApps:), @"la app (delante de las demás)");
        forbid(NSApplication.class, @selector(activate), @"la app (delante de las demás)");
        for (NSString *name in @[@"openURL:", @"openURL:configuration:completionHandler:", @"openURLs:withApplicationAtURL:configuration:completionHandler:",
                                 @"openApplicationAtURL:configuration:completionHandler:", @"selectFile:inFileViewerRootedAtPath:", @"activateFileViewerSelectingURLs:"])
            forbid(NSWorkspace.class, NSSelectorFromString(name), @"otra app");
        forbidShowing();
    }
}
