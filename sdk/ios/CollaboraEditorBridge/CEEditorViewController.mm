#import "config.h"
#import "CEEditorViewController.h"
#import <WebKit/WebKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <COKit/COKit.hxx>
#import "ios.h"
#import "MobileApp.hpp"
#import "FakeSocket.hpp"
#include <sys/stat.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>

@implementation CEEditorViewController {
    BOOL _ready;
    BOOL _configuring;
    BOOL _reviewEditRequested;
    BOOL _reviewCommandsSent;
    BOOL _finalViewCommandSent;
    BOOL _modified;
    BOOL _saved;
    BOOL _closing;
    BOOL _closeAfterSave;
    BOOL _pipeReady;
    BOOL _superByeSent;
    BOOL _didAppear;
    BOOL _dismissStarted;
    NSString *_saveRequest;
    NSString *_pendingCloseRequest;
    NSString *_barrierId;
    NSString *_baselineId;
    NSString *_initialDigest;
}
- (void)emit:(NSDictionary *)event {
    if (self.editorEvent) self.editorEvent(event);
}
- (NSError *)failure:(NSString *)message {
    return [NSError errorWithDomain:@"CollaboraEditor" code:2 userInfo:@{NSLocalizedDescriptionKey:message}];
}
- (void)viewDidLoad {
    // CODocument creates copyFileURL during openWithCompletionHandler, after
    // viewDidLoad. The bridge has already validated this immutable source.
    _initialDigest = [self digestForURL:self.document.fileURL];
    [super viewDidLoad];
    // Mode setup changes Writer's modified flag. Keep user input out until Kit
    // establishes a clean baseline and the editor reports ready.
    self.webView.userInteractionEnabled = NO;
    if (!_initialDigest) {
        [self emit:@{ @"type":@"error", @"errorMsg":@"Cannot read the initial document; working copy retained" }];
        [self finishReturn];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!self->_ready && !self->_closing) {
            [self emit:@{@"type":@"error", @"errorMsg":@"Editor load timed out; working copy retained"}];
            [self finishReturn];
        }
    });
    if (@available(iOS 16.4, *)) {
#if DEBUG
        self.webView.inspectable = YES;
#endif
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _didAppear = YES;
    if (_closing) {
        if (_pipeReady) [self startPipeDismiss];
        else [self startDirectDismiss];
    }
}
- (void)collaboraDocumentOpenFailed {
    if (_closing) return;
    [self emit:@{@"type":@"error", @"errorMsg":@"Word document could not be opened; working copy retained"}];
    [self finishReturn];
}
- (BOOL)collaboraSessionClosing {
    return _closing;
}
- (void)collaboraForwardingPipeReady {
    _pipeReady = YES;
    if (_closing && !_dismissStarted) [self startPipeDismiss];
}
- (void)startPipeDismiss {
    if (_superByeSent || _dismissStarted) return;
    _superByeSent = YES;
    // Upstream bye is patched to retain the session file.
    [super bye];
}
- (void)startDirectDismiss {
    if (_dismissStarted || !_didAppear) return;
    if (self.document->fakeClientFd >= 0) {
        fakeSocketClose(self.document->fakeClientFd);
        self.document->fakeClientFd = -1;
    }
    [self dismissDocumentViewController];
}
- (NSString *)digestForURL:(NSURL *)url {
    if (!url || !url.isFileURL) return nil;
    NSInputStream *input = [NSInputStream inputStreamWithURL:url];
    if (!input) return nil;
    [input open];
    if (input.streamStatus == NSStreamStatusError) return nil;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    uint8_t buffer[65536];
    NSInteger count;
    while ((count = [input read:buffer maxLength:sizeof(buffer)]) > 0) CC_SHA256_Update(&context, buffer, (CC_LONG)count);
    [input close];
    if (count < 0) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (NSUInteger i = 0; i < CC_SHA256_DIGEST_LENGTH; ++i) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}
- (void)runScript:(NSString *)script request:(NSString *)request {
    [self.webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (error) {
            [self emit:@{@"type":@"error", @"requestId":request ?: @"", @"errorMsg":error.localizedDescription}];
        } else if (request.length > 0) {
            [self emit:@{@"type":@"commandDispatched", @"requestId":request}];
        }
    }];
}
- (void)completeReady {
    // closeapp posts BYE and then normally removes the map in the same JS turn.
    // Native BYE saves asynchronously, so keep its input queue alive until
    // dismissDocumentViewController releases the WebView after saving.
    [self.webView evaluateJavaScript:@"(function(){if(!window.app||!app.map||!app.map._disableDefaultAction)throw new Error('Editor close hook unavailable');app.map._disableDefaultAction['UI_Close']=true;return true;})()"
                     completionHandler:^(id result, NSError *error) {
        if (self->_closing) return;
        if (error || ![result respondsToSelector:@selector(boolValue)] || ![result boolValue]) {
            self->_configuring = NO;
            [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription ?: @"Editor close hook could not be configured"}];
            [self finishReturn];
            return;
        }
        self->_ready = YES;
        self->_configuring = NO;
        self.webView.userInteractionEnabled = YES;
        [self emit:@{@"type":@"ready"}];
    }];
}
- (void)requestCleanBaselineWithAttempts:(NSUInteger)attempts {
    if (_closing || _baselineId) return;
    NSString *identifier = NSUUID.UUID.UUIDString;
    _baselineId = identifier;
    DocumentData::setBaselineToken(self.document->appDocId, identifier.UTF8String);
    NSString *script = [NSString stringWithFormat:@"(function(){if(!window.app||!app.map||!app.map._textInput||!app.socket||!window.collaboraInputBarrier)return 'busy';if(!window.collaboraInputBarrier.flush()||!window.collaboraInputBarrier.isSettled()||!app.socket.socket||app.socket.socket.readyState!==1)return 'busy';app.socket.sendMessage('collabora-cleanbaseline id=%@');return 'sent';})()", identifier];
    [self.webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (self->_closing || ![self->_baselineId isEqualToString:identifier]) return;
        if (!error && [result isEqual:@"sent"]) return;
        self->_baselineId = nil;
        DocumentData::clearBaselineToken(self.document->appDocId);
        if (attempts == 0) {
            self->_configuring = NO;
            [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription ?: @"Editor baseline could not be established"}];
            [self finishReturn];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self requestCleanBaselineWithAttempts:attempts - 1];
        });
    }];
}
- (void)configureReviewWithAttempts:(NSUInteger)attempts {
    if (_closing) return;
    NSString *script = _reviewCommandsSent
      ? @"(function(){if(!window.app||!app.map||!app.map.stateChangeHandler)return 'waiting';var h=app.map.stateChangeHandler;return String(h.getItemValue('.uno:TrackChanges'))==='true'&&String(h.getItemValue('.uno:ShowTrackedChanges'))==='false'?'confirmed':'waiting';})()"
      : [NSString stringWithFormat:@"(function(){if(!window.app||!app.map||!app.map._docLoaded||!app.map._docLayer||!app.socket||!app.socket.connected())return 'waiting';if(!app.map.isEditMode()){if(!%@){app.map._switchToEditMode();return 'requested';}return 'waiting';}app.map.sendUnoCommand('.uno:TrackChanges',{TrackChanges:{type:'boolean',value:true}});app.map.sendUnoCommand('.uno:ShowTrackedChanges',{ShowTrackedChanges:{type:'boolean',value:false}});return 'sent';})()", _reviewEditRequested ? @"true" : @"false"];
    [self.webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (self->_closing) return;
        if (!error && [result isEqual:@"requested"]) self->_reviewEditRequested = YES;
        if (!error && [result isEqual:@"sent"]) self->_reviewCommandsSent = YES;
        if (!error && [result isEqual:@"confirmed"]) { [self requestCleanBaselineWithAttempts:100]; return; }
        if (attempts == 0) {
            self->_configuring = NO;
            [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription ?: @"Review mode could not be configured"}];
            [self finishReturn];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self configureReviewWithAttempts:attempts - 1];
        });
    }];
}
- (void)configureFinalViewWithAttempts:(NSUInteger)attempts {
    if (_closing) return;
    NSString *script = _finalViewCommandSent
      ? @"(function(){if(!window.app||!app.map||!app.map.stateChangeHandler)return false;return String(app.map.stateChangeHandler.getItemValue('.uno:ShowTrackedChanges'))==='false';})()"
      : @"(function(){if(!window.app||!app.map||!app.map._docLoaded||!app.socket||!app.socket.connected())return false;app.socket.sendMessage('uno .uno:ShowTrackedChanges '+JSON.stringify({ShowTrackedChanges:{type:'boolean',value:false}}));return true;})()";
    [self.webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (self->_closing) return;
        if (!error && [result respondsToSelector:@selector(boolValue)] && [result boolValue]) {
            if (!self->_finalViewCommandSent) self->_finalViewCommandSent = YES;
            else {
                [self requestCleanBaselineWithAttempts:100];
                return;
            }
        }
        if (attempts == 0) {
            self->_configuring = NO;
            [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription ?: @"Final view could not be configured"}];
            [self finishReturn];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self configureFinalViewWithAttempts:attempts - 1];
        });
    }];
}
- (void)receiveEngineMessage:(NSString *)message {
    if (_closing) return;
    if ([message hasPrefix:@"collabora-cleanbaseline: "] && _baselineId) {
        NSString *prefix = [@"collabora-cleanbaseline: id=" stringByAppendingString:_baselineId];
        if ([message hasPrefix:prefix]) {
            BOOL success = [[message stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                            isEqualToString:[prefix stringByAppendingString:@" result=ok"]];
            _baselineId = nil;
            if (!success) {
                _configuring = NO;
                [self emit:@{@"type":@"error", @"errorMsg":@"Editor baseline reset failed"}];
                [self finishReturn];
                return;
            }
            _modified = NO;
            _saved = NO;
            [self emit:@{@"type":@"modifiedStatus", @"modified":@NO}];
            [self completeReady];
            return;
        }
    }
    if ([message hasPrefix:@"status:"] && !_ready && !_configuring) {
        if ([self.editorMode isEqualToString:@"revision"] || [self.editorOptions[@"enableTrackChanges"] boolValue]) {
            _configuring = YES;
            [self configureReviewWithAttempts:50];
        } else if ([self.editorOptions[@"collaboraFinalView"] boolValue]) {
            _configuring = YES;
            [self configureFinalViewWithAttempts:50];
        } else {
            _configuring = YES;
            [self requestCleanBaselineWithAttempts:100];
        }
    }
    if ([message hasPrefix:@"statechanged: .uno:ModifiedStatus="]) {
        BOOL changed = [message hasSuffix:@"true"];
        if (changed) _saved = NO;
        _modified = changed;
        [self emit:@{@"type":@"modifiedStatus", @"modified":@(changed)}];
    }
    if ([message hasPrefix:@"collabora-savebarrier: "] && _barrierId) {
        NSString *expected = [@"collabora-savebarrier: id=" stringByAppendingString:_barrierId];
        if ([[message stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqualToString:expected]) {
            _barrierId = nil;
            if (!_modified && !_saved) {
                NSString *request = _saveRequest;
                NSString *pendingClose = _pendingCloseRequest;
                BOOL closeAfterSave = _closeAfterSave;
                _saveRequest = nil;
                _pendingCloseRequest = nil;
                _closeAfterSave = NO;
                self.webView.userInteractionEnabled = YES;
                NSDictionary *event = @{ @"type":@"saveCompleted", @"requestId":request,
                                         @"success":@NO, @"result":@"unmodified", @"modified":@NO };
                [self emit:event];
                if (pendingClose) [self emit:@{ @"type":@"saveCompleted", @"requestId":pendingClose,
                                              @"success":@NO, @"result":@"unmodified", @"modified":@NO }];
                if (closeAfterSave) [self finishReturn];
            } else {
                [self snapshotSave];
            }
        }
    }
}
- (void)failSave:(NSString *)message {
    if (!_saveRequest || _closing) return;
    NSString *request = _saveRequest ?: @"";
    NSString *pendingClose = _pendingCloseRequest;
    _saveRequest = nil;
    _pendingCloseRequest = nil;
    _barrierId = nil;
    _closeAfterSave = NO;
    self.webView.userInteractionEnabled = YES;
    [self emit:@{@"type":@"saveCompleted", @"requestId":request, @"success":@NO,
                @"modified":@(_modified), @"errorMsg":message,
                @"workingPath":self.document->copyFileURL.absoluteString ?: @""}];
    if (pendingClose) [self emit:@{@"type":@"saveCompleted", @"requestId":pendingClose, @"success":@NO,
                                  @"modified":@(_modified), @"errorMsg":message}];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closing || !self.view.window || self.presentedViewController) return;
        NSString *detail = [NSString stringWithFormat:@"%@\n工作副本已保留。请继续编辑后重试保存。", message];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"保存失败"
                                                                       message:detail
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"继续编辑" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}
- (void)snapshotSave {
    if (!_saveRequest || _closing) return;
    NSURL *working = self.document->copyFileURL;
    NSString *format = working.pathExtension.lowercaseString;
    if (![format isEqualToString:@"doc"] && ![format isEqualToString:@"docx"]) {
        [self failSave:@"Unsupported Word format"];
        return;
    }
    NSString *temporaryName = [NSString stringWithFormat:@".collabora-save-%@.%@", NSUUID.UUID.UUIDString, format];
    NSURL *temporary = [[working URLByDeletingLastPathComponent] URLByAppendingPathComponent:temporaryName];
    BOOL saved = NO;
    @try {
        try {
            auto document = DocumentData::get(self.document->appDocId).loKitDocument;
            saved = document && document->saveAs(temporary.absoluteString.UTF8String, format.UTF8String, nullptr);
        } catch (const std::exception &exception) {
            [self failSave:[NSString stringWithUTF8String:exception.what()] ?: @"COKit save failed"];
            return;
        } catch (...) {
            [self failSave:@"COKit save failed"];
            return;
        }
        struct stat outputStat;
        if (!saved || stat(temporary.path.fileSystemRepresentation, &outputStat) != 0 ||
            !S_ISREG(outputStat.st_mode) || outputStat.st_size <= 0) {
            [self failSave:@"COKit did not produce a readable document"];
            return;
        }
        int descriptor = open(temporary.path.fileSystemRepresentation, O_RDONLY);
        if (descriptor < 0 || fsync(descriptor) != 0) {
            if (descriptor >= 0) close(descriptor);
            [self failSave:@"Saved document could not be flushed to storage"];
            return;
        }
        close(descriptor);
        if (rename(temporary.path.fileSystemRepresentation, working.path.fileSystemRepresentation) != 0) {
            [self failSave:[NSString stringWithFormat:@"Saved document could not replace working copy (%d)", errno]];
            return;
        }
        NSString *digest = [self digestForURL:working];
        if (!digest) { [self failSave:@"Saved working copy cannot be verified"]; return; }
        _saved = YES;
        _modified = NO;
        NSString *request = _saveRequest;
        NSString *pendingClose = _pendingCloseRequest;
        BOOL closeAfterSave = _closeAfterSave;
        _saveRequest = nil;
        _pendingCloseRequest = nil;
        _closeAfterSave = NO;
        self.webView.userInteractionEnabled = YES;
        NSDictionary *event = @{@"type":@"saveCompleted", @"requestId":request, @"success":@YES,
                                @"modified":@(![digest isEqualToString:_initialDigest]), @"workingPath":working.absoluteString};
        [self emit:event];
        if (pendingClose) [self emit:@{@"type":@"saveCompleted", @"requestId":pendingClose, @"success":@YES,
                                      @"modified":@(![digest isEqualToString:_initialDigest]), @"workingPath":working.absoluteString}];
        if (closeAfterSave) [self finishReturn];
    } @finally {
        [[NSFileManager defaultManager] removeItemAtURL:temporary error:nil];
    }
}
- (void)save:(NSString *)request close:(BOOL)close {
    if (_saveRequest) {
        if (close && !_pendingCloseRequest) {
            _pendingCloseRequest = request;
            _closeAfterSave = YES;
        } else {
            [self emit:@{@"type":@"saveCompleted", @"requestId":request, @"success":@NO,
                        @"errorMsg":@"Another save is still in progress"}];
        }
        return;
    }
    if ([self.editorMode isEqualToString:@"readonly"]) {
        if (_modified) {
            _saveRequest = request;
            [self failSave:@"Read-only document changed unexpectedly; recovery copy retained"];
            return;
        }
        [self emit:@{@"type":@"saveCompleted", @"requestId":request, @"success":@NO,
                    @"result":@"unmodified", @"modified":@NO,
                    @"workingPath":self.document->copyFileURL.absoluteString ?: @""}];
        if (close) [self finishReturn];
        return;
    }
    _saveRequest = request;
    _closeAfterSave = close;
    _barrierId = NSUUID.UUID.UUIDString;
    self.webView.userInteractionEnabled = NO;
    // TextInput._onBlur aborts an active composition. Never blur an unfinished
    // IME candidate; keep the session open so the user can commit and retry.
    [self.webView evaluateJavaScript:@"(function(){if(!window.app||!app.map||!app.map._textInput)throw new Error('Editor text input unavailable');return !!app.map._textInput._isComposing;})()"
                 completionHandler:^(id result, NSError *error) {
        if (![self->_saveRequest isEqual:request]) return;
        if (error) { [self failSave:error.localizedDescription]; return; }
        if ([result boolValue]) { [self failSave:@"Finish the current IME composition before saving"]; return; }
        [self.webView endEditing:YES];
        [self sendSaveBarrierWhenSettled:request attempts:50];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if ([self->_saveRequest isEqual:request]) [self failSave:@"Save barrier timed out; working copy retained"];
    });
}
- (void)sendSaveBarrierWhenSettled:(NSString *)request attempts:(NSUInteger)attempts {
    if (![self->_saveRequest isEqual:request] || _closing) return;
    NSString *script = [NSString stringWithFormat:@"(function(){if(!window.app||!app.map||!app.map._textInput||!app.socket||!window.collaboraInputBarrier||typeof window.collaboraInputBarrier.flush!=='function'||typeof window.collaboraInputBarrier.isSettled!=='function')throw new Error('Editor input queue unavailable');if(app.map._textInput._isComposing)return 'composing';if(!window.collaboraInputBarrier.flush()||!window.collaboraInputBarrier.isSettled())return 'busy';if(!app.socket.socket||app.socket.socket.readyState!==1)return 'busy';app.socket.sendMessage('collabora-savebarrier id=%@');return 'sent';})()", _barrierId];
    [self.webView evaluateJavaScript:script completionHandler:^(id value, NSError *error) {
        if (![self->_saveRequest isEqual:request]) return;
        if (error) { [self failSave:error.localizedDescription]; return; }
        if ([value isEqual:@"sent"]) return;
        if ([value isEqual:@"composing"]) {
            [self failSave:@"Finish the current IME composition before saving"];
            return;
        }
        if (attempts == 0) {
            [self failSave:@"Editor input queue did not settle; working copy retained"];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self sendSaveBarrierWhenSettled:request attempts:attempts - 1];
        });
    }];
}
- (void)bye {
    if (_closing) return;
    if (!_ready) { [self finishReturn]; return; }
    [self save:[@"native-back-" stringByAppendingString:NSUUID.UUID.UUIDString] close:YES];
}
- (void)finishReturn {
    if (_closing) return;
    _closing = YES;
    DocumentData::clearBaselineToken(self.document->appDocId);
    if (_pipeReady) {
        [self startPipeDismiss];
    } else {
        // The upstream pipe is not initialized; close only the standalone socket.
        [self startDirectDismiss];
    }
}
- (void)dismissDocumentViewController {
    if (_dismissStarted) return;
    _dismissStarted = YES;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    NSString *working = self.document->copyFileURL.absoluteString ?: @"";
    [self.document closeWithCompletionHandler:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSString *name in @[@"debug", @"lok", @"error"]) {
                [self.webView.configuration.userContentController removeScriptMessageHandlerForName:name];
            }
            self.webView.navigationDelegate = nil;
            self.webView.UIDelegate = nil;
            [self.webView removeFromSuperview];
            self.webView = nil;
            [self dismissViewControllerAnimated:YES completion:^{
                NSString *digest = [self digestForURL:self.document->copyFileURL];
                // A later edit can clear _saved, then undo back to the last saved
                // state. Compare the persisted copy with the opening content so
                // that this confirmed save is still returned to the caller.
                BOOL changed = self->_modified || (digest && ![digest isEqualToString:self->_initialDigest]);
                BOOL completed = success && digest != nil;
                [self emit:@{@"type":@"returned", @"modified":@(changed), @"dirty":@(self->_modified || self->_saveRequest != nil),
                            @"success":@(completed), @"workingPath":working,
                            @"errorMsg":completed ? @"" : @"Document close or working copy verification failed; recovery copy retained"}];
                self.editorEvent = nil;
            }];
        });
    }];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self emit:@{@"type":@"error", @"errorMsg":@"Editor WebView terminated; working document retained"}];
    [self finishReturn];
}
- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription}];
    [self finishReturn];
}
- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self emit:@{@"type":@"error", @"errorMsg":error.localizedDescription}];
    [self finishReturn];
}
- (NSString *)executeRequest:(NSDictionary *)request error:(NSError **)error {
    if (!_ready || _closing) { if (error) *error = [self failure:@"Editor is not ready"]; return nil; }
    NSString *identifier = [request[@"requestId"] isKindOfClass:NSString.class] ? request[@"requestId"] : NSUUID.UUID.UUIDString;
    NSString *action = request[@"action"];
    if ([action isEqual:@"close"] || [action isEqual:@"save"]) {
        [self save:identifier close:[action isEqual:@"close"]];
        return identifier;
    }
    NSString *command = request[@"command"];
    if (![action isEqual:@"command"] || ![command isKindOfClass:NSString.class] || ![command hasPrefix:@".uno:"]) {
        if (error) *error = [self failure:@"Unsupported editor request"];
        return nil;
    }
    if ([self.editorMode isEqual:@"readonly"]) {
        if (error) *error = [self failure:@"Commands that may edit a read-only document are disabled"];
        return nil;
    }
    if ([command isEqual:@".uno:Save"]) { [self save:identifier close:NO]; return identifier; }
    if ([command isEqual:@".uno:CloseDoc"] || [command isEqual:@".uno:CloseWin"] || [command isEqual:@".uno:Quit"]) {
        [self save:identifier close:YES]; return identifier;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:error];
    if (!data) return nil;
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *script = [NSString stringWithFormat:@"(function(r){if(!window.app||!app.map)throw new Error('Editor not ready');app.map.sendUnoCommand(r.command,r.args||{},r.force===true);})(%@)", json];
    [self runScript:script request:identifier];
    return identifier;
}
@end
