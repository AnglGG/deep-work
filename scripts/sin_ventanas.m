// Va dentro de todos los ejecutables de prueba (`build_harness`). Se ejecutan en el Mac mientras alguien lo usa: ninguno puede
// abrir un menú, una hoja, un panel o una ventana de verdad, ni quedarse esperando. Si uno lo intenta, termina en ese momento
// con el código 97 y dice desde dónde. Si pasa CHECKS_LIMIT segundos sin avanzar ninguna comprobación (90 si no se dice; 0, sin
// tope), también se cierra: `avance.swift` vuelve a contar en cada una.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <execinfo.h>

static void refuse(NSString *what) {
    fprintf(stderr, "✗ la prueba intentó %s\n", what.UTF8String);
    void *stack[40];
    backtrace_symbols_fd(stack, backtrace(stack, 40), STDERR_FILENO);
    _exit(97);
}

static void forbid(Class owner, SEL selector, NSString *what) {
    Method method = class_getInstanceMethod(owner, selector);
    // Añadido a la propia clase: si lo hereda, la de arriba se queda como estaba.
    if (method) class_replaceMethod(owner, selector, imp_implementationWithBlock(^(id self) { refuse([NSString stringWithFormat:@"abrir %@ en la pantalla", what]); }), method_getTypeEncoding(method));
}

// Poner una ventana delante o detrás la enseña; quitarla (`orderOut`) pasa por el mismo sitio y sí se puede.
static void forbidShowing(void) {
    SEL order = @selector(orderWindow:relativeTo:), visible = @selector(setIsVisible:);
    void (*move)(id, SEL, NSWindowOrderingMode, NSInteger) = (void *)class_getMethodImplementation(NSWindow.class, order);
    void (*show)(id, SEL, BOOL) = (void *)class_getMethodImplementation(NSWindow.class, visible);
    method_setImplementation(class_getInstanceMethod(NSWindow.class, order), imp_implementationWithBlock(^(id self, NSWindowOrderingMode place, NSInteger other) {
        if (place != NSWindowOut) refuse(@"abrir una ventana en la pantalla");
        move(self, order, place, other);
    }));
    method_setImplementation(class_getInstanceMethod(NSWindow.class, visible), imp_implementationWithBlock(^(id self, BOOL on) {
        if (on) refuse(@"abrir una ventana en la pantalla");
        show(self, visible, on);
    }));
}

// Una medida infinita o que no es un número (una división entre cero, un `CGRect.null`) no se ve: AppKit solo la anota en el registro y
// la vista queda fuera de sitio. Aquí termina la prueba, y la pila dice qué vista es. Con CHECKS_KEEP_GOING las dice todas y sigue.
static void note(NSString *what) {
    fprintf(stderr, "✗ la prueba intentó %s\n", what.UTF8String);
    void *stack[24];
    backtrace_symbols_fd(stack, backtrace(stack, 24), STDERR_FILENO);
}
static void demandFinite(NSView *view, const char *what, const CGFloat *values, int count) {
    for (int i = 0; i < count; i++) if (!isfinite(values[i])) {
        NSString *said = [NSString stringWithFormat:@"poner a %@ una medida que no es finita (%s %d: %f)", view.class, what, i, values[i]];
        if (!getenv("CHECKS_KEEP_GOING")) refuse(said);
        note(said);
        return;
    }
}
static void watchGeometry(void) {
    for (NSString *name in @[@"setFrame:", @"setBounds:"]) {
        SEL selector = NSSelectorFromString(name);
        void (*set)(id, SEL, NSRect) = (void *)class_getMethodImplementation(NSView.class, selector);
        method_setImplementation(class_getInstanceMethod(NSView.class, selector), imp_implementationWithBlock(^(NSView *self, NSRect rect) {
            demandFinite(self, sel_getName(selector), (CGFloat[]){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height}, 4);
            set(self, selector, rect);
        }));
    }
    for (NSString *name in @[@"setFrameOrigin:", @"setBoundsOrigin:"]) {
        SEL selector = NSSelectorFromString(name);
        void (*set)(id, SEL, NSPoint) = (void *)class_getMethodImplementation(NSView.class, selector);
        method_setImplementation(class_getInstanceMethod(NSView.class, selector), imp_implementationWithBlock(^(NSView *self, NSPoint point) {
            demandFinite(self, sel_getName(selector), (CGFloat[]){point.x, point.y}, 2);
            set(self, selector, point);
        }));
    }
    for (NSString *name in @[@"setFrameSize:", @"setBoundsSize:"]) {
        SEL selector = NSSelectorFromString(name);
        void (*set)(id, SEL, NSSize) = (void *)class_getMethodImplementation(NSView.class, selector);
        method_setImplementation(class_getInstanceMethod(NSView.class, selector), imp_implementationWithBlock(^(NSView *self, NSSize size) {
            demandFinite(self, sel_getName(selector), (CGFloat[]){size.width, size.height}, 2);
            set(self, selector, size);
        }));
    }
    // Lo mismo por el otro camino, el de las reglas de colocación: por encima de un millón de puntos AppKit la cambia por otra.
    SEL constant = @selector(setConstant:);
    void (*set)(id, SEL, CGFloat) = (void *)class_getMethodImplementation(NSLayoutConstraint.class, constant);
    method_setImplementation(class_getInstanceMethod(NSLayoutConstraint.class, constant), imp_implementationWithBlock(^(NSLayoutConstraint *self, CGFloat value) {
        if (!isfinite(value) || fabs(value) > 1e6) {
            NSString *said = [NSString stringWithFormat:@"poner a %@ una distancia imposible (setConstant: %g)", [self.firstItem class], value];
            if (!getenv("CHECKS_KEEP_GOING")) refuse(said);
            note(said);
        }
        set(self, constant, value);
    }));
}

__attribute__((constructor)) static void install(void) {
    const char *asked = getenv("CHECKS_LIMIT");
    unsigned limit = asked ? (unsigned)atoi(asked) : 90;
    if (limit) alarm(limit);
    @autoreleasepool {
        // Cualquier menú, lo abra quien lo abra (`popUp`, un botón, un desplegable).
        [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) { refuse(@"abrir un menú en la pantalla"); }];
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
        watchGeometry();
    }
}
