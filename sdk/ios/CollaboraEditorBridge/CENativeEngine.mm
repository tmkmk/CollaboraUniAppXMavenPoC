#import "config.h"
#import "CENativeEngine.h"
#import "CEEditorViewController.h"
#import "CODocument.h"
#import "ios.h"
#import "AppDelegate.h"
#include <COKit/COKitInit.h>
#include <comphelper/kit.hxx>
#include <i18nlangtag/languagetag.hxx>
#include "SetupKitEnvironment.hpp"
#include "Kit.hpp"
#include "COOLWSD.hpp"
#include "FakeSocket.hpp"
#include "Log.hpp"
#include <string>

NSString *app_locale;
NSString *app_text_direction;

@interface CEDocument : CODocument
@end
@implementation CEDocument
- (void)send2JS:(const char *)buffer length:(int)length {
    if (length <= 0) return;
    NSString *message = [[NSString alloc] initWithBytes:buffer length:length encoding:NSUTF8StringEncoding];
    if (message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [(CEEditorViewController *)self.viewController receiveEngineMessage:message];
        });
    }
    [super send2JS:buffer length:length];
}
@end

@implementation CENativeEngine {
    BOOL _starting;
    BOOL _ready;
    BOOL _failed;
    CEEditorViewController *_controller;
    std::string _author;
}
+ (instancetype)shared {
    static CENativeEngine *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [CENativeEngine new]; });
    return instance;
}
- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(engineStopped:) name:@"CollaboraEngineStopped" object:nil];
    }
    return self;
}
- (void)engineStopped:(NSNotification *)notification {
    _failed = YES;
    _ready = NO;
    if (_controller.editorEvent) {
        _controller.editorEvent(@{@"type":@"error", @"errorMsg":@"Native engine stopped; working document retained. Restart the app to recover."});
    }
}
- (NSError *)error:(NSString *)message {
    return [NSError errorWithDomain:@"CollaboraEditor" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
- (void)initializeWithProfile:(NSURL *)profile completion:(void (^)(NSError *))completion {
    NSAssert(NSThread.isMainThread, @"Initialize on the main queue");
    if (_ready) { completion(nil); return; }
    if (_starting || _failed) { completion([self error:@"Engine initialization is unavailable"]); return; }
    NSURL *resourceRoot = [[NSBundle bundleForClass:self.class] URLForResource:@"CollaboraResources" withExtension:@"bundle"];
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *relative in @[@"fundamentalrc", @"unorc", @"cool.html", @"program"]) {
        if (!resourceRoot || ![files fileExistsAtPath:[resourceRoot URLByAppendingPathComponent:relative].path]) {
            completion([self error:[@"Bundled engine resource missing: " stringByAppendingString:relative]]);
            return;
        }
    }
    NSURL *icu = nil;
    for (NSURL *entry in [files contentsOfDirectoryAtURL:resourceRoot includingPropertiesForKeys:nil options:0 error:nil]) {
        if ([entry.lastPathComponent hasPrefix:@"icudt"] && [entry.pathExtension isEqual:@"dat"]) { icu = entry; break; }
    }
    if (!icu) { completion([self error:@"Bundled ICU data missing"]); return; }
    NSURL *cache = [profile URLByAppendingPathComponent:@"cache" isDirectory:YES];
    NSError *directoryError = nil;
    if (![files createDirectoryAtURL:cache withIntermediateDirectories:YES attributes:nil error:&directoryError]) {
        completion(directoryError); return;
    }
    setenv("COLLABORA_RESOURCE_ROOT", resourceRoot.absoluteString.UTF8String, 1);
    setenv("COLLABORA_CACHE_DIR", cache.path.UTF8String, 1);
    setenv("URE_BOOTSTRAP", [resourceRoot URLByAppendingPathComponent:@"fundamentalrc"].absoluteString.UTF8String, 1);
    setenv("URE_UNO_INI_URI", [resourceRoot URLByAppendingPathComponent:@"unorc"].absoluteString.UTF8String, 1);
    setenv("LIBREOFFICE_ICU_DATA", icu.path.UTF8String, 1);
    _starting = YES;
    setupKitEnvironment(UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? "notebookbar" : "");
    Log::initialize("CollaboraEditor", "warning");
    app_locale = NSLocale.preferredLanguages.firstObject ?: @"en-US";
    app_text_direction = [NSLocale characterDirectionForLanguage:app_locale] == NSLocaleLanguageDirectionRightToLeft ? @"rtl" : @"";
    // Do not replace the host AppDelegate or clear its temporary directory.
    lo_kit = cok_init_2([resourceRoot URLByAppendingPathComponent:@"program"].path.UTF8String, profile.absoluteString.UTF8String);
    if (!lo_kit) { _starting = NO; _failed = YES; completion([self error:@"Native engine initialization failed"]); return; }
    comphelper::COKit::setLanguageTag(LanguageTag(OUString::fromUtf8(OString(app_locale.UTF8String)), true));
    runKitLoopInAThread();
    fakeSocketSetLoggingCallback([](const std::string& line) { LOG_INF_NOFILE(line); });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        try {
            std::string executable(NSBundle.mainBundle.executablePath.UTF8String);
            char *arguments[] = {executable.data(), nullptr};
            COOLWSD server;
            server.run(1, arguments);
        } catch (const std::exception &exception) {
            NSLog(@"Collabora server stopped: %s", exception.what());
        } catch (...) {
            NSLog(@"Collabora server stopped with an unknown exception");
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [self engineStopped:nil]; });
    });
    [self awaitServer:completion attempts:300];
}
- (void)awaitServer:(void (^)(NSError *))completion attempts:(NSUInteger)attempts {
    if (_failed || attempts == 0) { _starting = NO; _failed = YES; completion([self error:@"Native engine startup timed out"]); return; }
    if (coolwsd_server_socket_fd >= 0) { _starting = NO; _ready = YES; completion(nil); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self awaitServer:completion attempts:attempts - 1];
    });
}
- (UIViewController *)presenter {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.isKeyWindow) continue;
            UIViewController *controller = window.rootViewController;
            while (controller.presentedViewController) controller = controller.presentedViewController;
            return controller;
        }
    }
    // The uni-app offline host may use the pre-scene AppDelegate lifecycle.
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (!window.isKeyWindow) continue;
        UIViewController *controller = window.rootViewController;
        while (controller.presentedViewController) controller = controller.presentedViewController;
        return controller;
    }
    return nil;
}
- (BOOL)openWorkingFile:(NSURL *)file author:(NSString *)author mode:(NSString *)mode
            webOptions:(NSDictionary *)webOptions event:(void (^)(NSDictionary *))event error:(NSError **)error {
    UIViewController *presenter = [self presenter];
    if (!_ready || _controller || !presenter) { if (error) *error = [self error:@"Engine not ready or editor already open"]; return NO; }
    _author = std::string(author.UTF8String ?: "");
    user_name = _author.c_str();
    CEDocument *document = [[CEDocument alloc] initWithFileURL:file];
    document->fakeClientFd = -1;
    document->readOnly = [mode isEqualToString:@"readonly"];
    CEEditorViewController *controller = [CEEditorViewController new];
    controller.document = document;
    controller.editorMode = mode;
    controller.editorOptions = webOptions;
    document.viewController = controller;
    controller.modalPresentationStyle = UIModalPresentationFullScreen;
    controller.modalInPresentation = YES;
    __weak CENativeEngine *weakSelf = self;
    controller.editorEvent = ^(NSDictionary *message) {
        CENativeEngine *owner = weakSelf;
        if (owner && ([message[@"type"] isEqual:@"returned"] || [message[@"type"] isEqual:@"closed"])) owner->_controller = nil;
        event(message);
    };
    _controller = controller;
    [presenter presentViewController:controller animated:YES completion:nil];
    return YES;
}
- (NSString *)executeRequest:(NSDictionary *)request error:(NSError **)error {
    if (!_controller) { if (error) *error = [self error:@"No active editor"]; return nil; }
    return [_controller executeRequest:request error:error];
}
@end
