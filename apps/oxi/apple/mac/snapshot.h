// Test entry only. No desktop APIs or enumeration of other windows.
static BOOL exportWindow(NSWindow *window, NSString *directory) {
    if (!directory.isAbsolutePath || !window.visible || !NSThread.isMainThread) return NO;
    NSView *content = window.contentView;
    NSView *frame = content.superview ?: content;
    if (!frame || frame.window != window || NSIsEmptyRect(frame.bounds)) return NO;
    [frame layoutSubtreeIfNeeded];
    [window displayIfNeeded];
    NSBitmapImageRep *bitmap = [frame bitmapImageRepForCachingDisplayInRect:frame.bounds];
    if (!bitmap) return NO;
    [frame cacheDisplayInRect:frame.bounds toBitmapImageRep:bitmap];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!png.length) return NO;
    NSString *base = option(@"--changes") ? @"chat-diff" : option(@"--empty") ? @"empty" : option(@"--compact") ? @"compact" : @"mac";
    NSString *name = [NSString stringWithFormat:@"%@-%@.png",base,option(@"--dark") ? @"dark" : @"light"];
    NSString *path = [directory stringByAppendingPathComponent:name];
    NSError *error = nil;
    if (![png writeToFile:path options:NSDataWritingWithoutOverwriting error:&error]) {
        fprintf(stderr,"Snapshot failed: %s\n",error.localizedDescription.UTF8String);
        return NO;
    }
    printf("%s (%ld x %ld)\n",path.fileSystemRepresentation,(long)bitmap.pixelsWide,(long)bitmap.pixelsHigh);
    fflush(stdout);
    return YES;
}
