#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

#if DEBUG
static BOOL AcceptanceEnableInspectorInView(UIView *view) {
    BOOL found = NO;
    if (@available(iOS 16.4, *)) {
        if ([view isKindOfClass:[WKWebView class]]) {
            ((WKWebView *)view).inspectable = YES;
            found = YES;
        }
    }
    for (UIView *child in view.subviews) {
        found = AcceptanceEnableInspectorInView(child) || found;
    }
    return found;
}

static void AcceptanceFindWebView(NSUInteger attempts) {
    BOOL found = NO;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        found = AcceptanceEnableInspectorInView(window) || found;
    }
    if (!found && attempts > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            AcceptanceFindWebView(attempts - 1);
        });
    }
}

__attribute__((constructor)) static void AcceptanceInspectorSetup(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *notification) {
        AcceptanceFindWebView(120);
    }];
}
#endif
