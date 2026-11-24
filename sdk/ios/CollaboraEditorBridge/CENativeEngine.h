#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// Internal bridge to the statically linked upstream engine. All calls on the main queue.
@interface CENativeEngine : NSObject
+ (instancetype)shared;
- (void)initializeWithProfile:(NSURL *)profile completion:(void (^)(NSError * _Nullable))completion;
- (BOOL)openWorkingFile:(NSURL *)file author:(NSString *)author mode:(NSString *)mode
            webOptions:(NSDictionary *)webOptions event:(void (^)(NSDictionary *))event
                 error:(NSError **)error;
- (nullable NSString *)executeRequest:(NSDictionary *)request error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
