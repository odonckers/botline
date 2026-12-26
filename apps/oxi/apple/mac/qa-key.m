// Only linked into the local signed fixture app. The app never opens a transport.
#define OXI_KEY_QA 1
#import "qa-sidebar.m"

@interface SidebarQA : NSApplication <NSApplicationDelegate>
@property(copy) NSString *folder;
@property(strong) NSEvent *postedMove;
@property(strong) NSTimer *settle;
@property NSUInteger dispatched, posted, tracked, physical, settled;
@property BOOL started, focusPassed;
@end

@implementation SidebarQA
- (void)sendEvent:(NSEvent *)event {
    OxiRail *rail=liveWindow.navigator.rail;
    BOOL move=rail && event.type==NSEventTypeMouseMoved && event.window==rail.window;
    NSPoint point=NSZeroPoint;
    if (move) {
        point=[rail convertPoint:event.locationInWindow fromView:nil];
        move=NSPointInRect(point,rail.bounds);
    }
    NSUInteger before=rail.moves;
    [super sendEvent:event];
    // All inputs stay in this process. Never forward a fixture intent.
    outgoing=nil;
    if (!move) return;
    BOOL posted=event==self.postedMove || event.timestamp==self.postedMove.timestamp;
    self.dispatched++;
    if (posted) self.posted++;
    BOOL delivered=rail.moves>before;
    if (delivered) {
        self.tracked++;
        if (!posted) self.physical++;
    }
    if (posted || self.dispatched<=4 || self.dispatched%30==0)
        fprintf(stderr,"NSEvent mouseMoved source=%s number=%ld time=%.4f window=%ld key=%d rail=(%.1f,%.1f) flags=%lu owner=%s delivered=%d timer=%d\n",
            posted?"local-post":"window",(long)event.eventNumber,event.timestamp,(long)event.windowNumber,
            rail.window.isKeyWindow,point.x,point.y,(unsigned long)rail.area.options,kind(rail.area.owner),delivered,rail.decay.valid);
    if (!delivered && !rail.hasTrail) return;
    if (!self.settle) self.settle=[NSTimer scheduledTimerWithTimeInterval:EmberLife+0.23
        target:self selector:@selector(checkIdle:) userInfo:nil repeats:NO];
    else self.settle.fireDate=[NSDate dateWithTimeIntervalSinceNow:EmberLife+0.23];
}
- (void)checkIdle:(NSTimer *)timer {
    self.settle=nil;
    OxiRail *rail=liveWindow.navigator.rail;
    NSUInteger ticks=rail.ticks, events=self.dispatched;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (events!=self.dispatched || !rail.window.isKeyWindow) return;
        BOOL stopped=!rail.hasTrail && !rail.decay && ticks==rail.ticks;
        CHECK(stopped,"idle timer=%p trail=%d ticks=%lu->%lu",rail.decay,rail.hasTrail,
            (unsigned long)ticks,(unsigned long)rail.ticks);
        if (stopped) self.settled++;
        fprintf(stderr,"idle settled=%d delivered=%lu ticks=%lu idleExtra=%lu reduced=%d\n",
            stopped,(unsigned long)self.tracked,(unsigned long)rail.ticks,(unsigned long)(rail.ticks-ticks),rail.quiet);
    });
}
- (void)becameKey:(NSNotification *)note {
    if (self.started) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        NSWindow *w=liveWindow.window;
        if (self.started || !w.isKeyWindow || !self.isActive) return;
        self.started=YES;
        OxiNavigator *nav=liveWindow.navigator;
        OxiRail *rail=nav.rail;
        checkTracking(rail,"key");
        [w makeFirstResponder:nil];
        NSData *before=crop(rail,self.folder,@"key-before");
        NSUInteger draws=nav.current.focusDraws;
        keyboardFocus(w,nav.current,"key-selected");
        NSData *after=crop(rail,self.folder,@"key-focus");
        self.focusPassed=before && after && w.isKeyWindow && w.firstResponder==nav.current &&
            nav.current.focusDraws>draws && ![before isEqual:after];
        CHECK(self.focusPassed,"focus key=%d ringDraws=%lu changed=%d",w.isKeyWindow,
              (unsigned long)(nav.current.focusDraws-draws),![before isEqual:after]);
        fprintf(stderr,"key focus=%d ringDraws=%lu captures=%s\n",self.focusPassed,
            (unsigned long)(nav.current.focusDraws-draws),self.folder.fileSystemRepresentation);
        NSPoint point=[rail convertPoint:NSMakePoint(NSWidth(rail.bounds)*0.36,NSHeight(rail.bounds)*0.46) toView:nil];
        self.postedMove=[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:point modifierFlags:0
            timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil
            eventNumber:26 clickCount:0 pressure:0];
        // Normal application queue. No direct invocation of the tracking owner.
        [self postEvent:self.postedMove atStart:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            fprintf(stderr,"dispatch probe queued=%d posted=%lu ownerMoves=%lu ticks=%lu active=%d quiet=%d\n",
                self.postedMove!=nil,(unsigned long)self.posted,(unsigned long)rail.moves,
                (unsigned long)rail.ticks,rail.active,rail.quiet);
        });
    });
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }
- (void)applicationWillTerminate:(NSNotification *)note {
    OxiRail *rail=liveWindow.navigator.rail;
    [self.settle invalidate];
    if (!self.started || !self.tracked || (!rail.quiet && (!rail.ticks || !self.settled)))
        fprintf(stderr,"INCOMPLETE: key focus, tracking delivery or idle settlement unobserved\n");
    fprintf(stderr,"FINAL keyFocus=%d dispatched=%lu posted=%lu tracked=%lu windowTracked=%lu mouseMoved=%lu ticks=%lu settled=%lu failures=%d\n",
        self.focusPassed,(unsigned long)self.dispatched,(unsigned long)self.posted,(unsigned long)self.tracked,
        (unsigned long)self.physical,(unsigned long)rail.moves,(unsigned long)rail.ticks,(unsigned long)self.settled,failures);
    fflush(stderr);
}
@end

int main(void) {
    @autoreleasepool {
        NSBundle *bundle=NSBundle.mainBundle;
        VERIFY([bundle.bundleIdentifier isEqual:@"sh.botd.oxi.sidebarqa"]);
        NSString *folder=[bundle.bundlePath.stringByDeletingLastPathComponent
            stringByAppendingPathComponent:[@"key-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        VERIFY([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:NULL]);
        VERIFY(freopen([folder stringByAppendingPathComponent:@"events.log"].fileSystemRepresentation,"w",stderr));
        setbuf(stderr,NULL);
        SidebarQA *app=(SidebarQA *)[SidebarQA sharedApplication];
        app.folder=folder;
        app.delegate=app;
        NSData *json=[NSData dataWithContentsOfFile:[bundle pathForResource:@"fixture" ofType:@"json"]];
        VERIFY(json.length);
        NSArray *frames=[NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
        VERIFY(frames.count==2 && present(frames[0]) && present(frames[1]));
        NSWindow *w=liveWindow.window;
        w.title=@"Oxi Sidebar QA";
        w.acceptsMouseMovedEvents=YES;
        [NSNotificationCenter.defaultCenter addObserver:app selector:@selector(becameKey:) name:NSWindowDidBecomeKeyNotification object:w];
        [NSNotificationCenter.defaultCenter addObserver:app selector:@selector(becameKey:) name:NSApplicationDidBecomeActiveNotification object:app];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [w makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        [app run];
    }
    return 0;
}
