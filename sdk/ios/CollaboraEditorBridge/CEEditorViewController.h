#import "DocumentViewController.h"

NS_ASSUME_NONNULL_BEGIN
@interface CEEditorViewController : DocumentViewController
@property(nonatomic, copy) void (^editorEvent)(NSDictionary *);
@property(nonatomic, copy) NSString *editorMode;
@property(nonatomic, copy) NSDictionary *editorOptions;
- (void)receiveEngineMessage:(NSString *)message;
- (nullable NSString *)executeRequest:(NSDictionary *)request error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
