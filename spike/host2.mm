#import <Cocoa/Cocoa.h>
#include "mozilla/Bootstrap.h"
#import "GeckoView/GeckoViewSwiftSupport.h"

extern "C" void GeckoViewSetRuntime(id<SwiftGeckoViewRuntime>);

@interface StubDispatcher : NSObject <SwiftEventDispatcher>
@property(strong) id<GeckoEventDispatcher> gecko;
@property(copy) NSString* name;
@end
@implementation StubDispatcher
- (void)attach:(id<GeckoEventDispatcher>)gecko { self.gecko = gecko; }
- (void)dispatchToSwift:(NSString*)type message:(id)message callback:(id<EventCallback>)cb {
  NSLog(@"[host] %@ event: %@ %@", self.name, type, message);
  [cb sendSuccess:nil];
}
- (BOOL)hasListener:(NSString*)type { return YES; }
- (void)activate {
  NSLog(@"[host] %@ activate", self.name);
  if ([self.name isEqualToString:@"session"]) {
    [self.gecko dispatchToGecko:@"GeckoView:SetActive" message:@{@"active": @YES} callback:nil];
    const char* page = getenv("GV_PAGE");
    [self.gecko dispatchToGecko:@"GeckoView:LoadUri"
        message:@{@"uri": [NSString stringWithUTF8String:page ? page : "about:blank"], @"flags": @0, @"headerFilter": @1}
        callback:nil];
  }
}
@end

@interface StubRuntime : NSObject <SwiftGeckoViewRuntime>
@property(strong) StubDispatcher* rt;
@end
@implementation StubRuntime
- (instancetype)init { if ((self = [super init])) { _rt = [StubDispatcher new]; _rt.name = @"runtime"; } return self; }
- (id<SwiftEventDispatcher>)runtimeDispatcher { return self.rt; }
- (id<SwiftEventDispatcher>)dispatcherByName:(const char*)name {
  StubDispatcher* d = [StubDispatcher new]; d.name = [NSString stringWithUTF8String:name]; return d;
}
@end

static StubDispatcher* gSession;
static id<GeckoViewWindow> gGvWindow;
static NSWindow* gHostWindow;

static void openSession() {
  gSession = [StubDispatcher new];
  gSession.name = @"session";
  NSDictionary* init = @{
    @"settings": @{@"screenId": @0, @"useTrackingProtection": @NO, @"userAgentMode": @1,
                   @"viewportMode": @1, @"displayMode": @0, @"suspendMediaWhenInactive": @NO,
                   @"allowJavascript": @YES, @"fullAccessibilityTree": @NO, @"isPopup": @NO,
                   @"chromeUri": [NSNull null], @"sessionContextId": [NSNull null],
                   @"unsafeSessionContextId": [NSNull null], @"userAgentOverride": [NSNull null]},
    @"modules": @{@"GeckoViewContent": @YES, @"GeckoViewNavigation": @YES,
                  @"GeckoViewProgress": @YES, @"GeckoViewPermission": @YES},
  };
  gGvWindow = GeckoViewOpenWindow(@"host-session-1", gSession, init, false);
  NSLog(@"[host] GeckoViewOpenWindow -> %@", gGvWindow);
  if (!gGvWindow) return;
  NSView* v = [gGvWindow view];
  NSLog(@"[host] content view %@", v);
  if (getenv("GV_NO_EMBED")) {
    NSWindow* holder = v.window;
    NSLog(@"[host] NO_EMBED: showing holder window %@", holder);
    [holder setFrame:NSMakeRect(200, 200, 900, 600) display:YES];
    [holder makeKeyAndOrderFront:nil];
  } else {
  gHostWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 900, 600)
      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
      backing:NSBackingStoreBuffered defer:NO];
  gHostWindow.title = @"GeckoView host";
  v.frame = gHostWindow.contentView.bounds;
  v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [gHostWindow.contentView addSubview:v];
  [gHostWindow makeKeyAndOrderFront:nil];
  }
}

#import <IOSurface/IOSurface.h>
static void scanLayer(CALayer* l, int depth) {
  id c = l.contents;
  NSLog(@"[host] L%d %@ frame=%@ hidden=%d opacity=%.1f contents=%@ subs=%lu", depth, NSStringFromClass([l class]), NSStringFromRect(l.frame), l.hidden, l.opacity, c ? NSStringFromClass([c class]) : @"nil", (unsigned long)l.sublayers.count);
  if (c && CFGetTypeID((__bridge CFTypeRef)c) == IOSurfaceGetTypeID()) {
    IOSurfaceRef surf = (__bridge IOSurfaceRef)c;
    IOSurfaceLock(surf, kIOSurfaceLockReadOnly, NULL);
    size_t w = IOSurfaceGetWidth(surf), h = IOSurfaceGetHeight(surf), bpr = IOSurfaceGetBytesPerRow(surf);
    const uint8_t* base = (const uint8_t*)IOSurfaceGetBaseAddress(surf);
    long red = 0, white = 0, other = 0, total = 0;
    for (size_t y = 0; y < h; y += 2)
      for (size_t x = 0; x < w; x += 2) {
        const uint8_t* px = base + y * bpr + x * 4;  // BGRA
        uint8_t B = px[0], G = px[1], R = px[2];
        total++;
        if (R > 150 && G < 80 && B < 80) red++;
        else if (R > 240 && G > 240 && B > 240) white++;
        else other++;
      }
    if (red > 100 && getenv("GV_SHOT")) {
      CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
      CGContextRef c = CGBitmapContextCreate((void*)base, w, h, 8, bpr, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
      CGImageRef img = CGBitmapContextCreateImage(c);
      NSBitmapImageRep* rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
      [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithUTF8String:getenv("GV_SHOT")] atomically:YES];
      CGImageRelease(img); CGContextRelease(c); CGColorSpaceRelease(cs);
      NSLog(@"[host] wrote %s", getenv("GV_SHOT"));
    }
    IOSurfaceUnlock(surf, kIOSurfaceLockReadOnly, NULL);
    NSLog(@"[host] layer(depth %d) IOSurface %zux%zu red=%ld white=%ld other=%ld of %ld frame=%@", depth, w, h, red, white, other, total, NSStringFromRect(l.frame));
  }
  for (CALayer* s in l.sublayers) scanLayer(s, depth + 1);
}

static void snapshotWindow() {
  NSView* v = gGvWindow ? [gGvWindow view] : nil;
  if (!v) return;
  NSLog(@"[host] view frame %@ window %@ visible=%d", NSStringFromRect(v.frame), v.window, v.window.isVisible);
  scanLayer(v.layer, 0);
}

int main(int argc, char** argv) {
  auto bootstrap = mozilla::GetBootstrap();
  if (bootstrap.isErr()) { fprintf(stderr, "Couldn't load XPCOM.\n"); return 255; }
  auto b = bootstrap.unwrap();
  b->NS_LogInit();
  GeckoViewSetRuntime([StubRuntime new]);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ openSession(); });
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ snapshotWindow(); });
  mozilla::BootstrapConfig config;
  config.appData = nullptr;
  config.appDataPath = getenv("GV_APP_INI");
  int rc = b->XRE_main(argc, argv, config);
  b->NS_LogTerm();
  return rc;
}
