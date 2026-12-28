//
//  WQAccessBridge.h
//  Endorphin
//
//  Sandbox-escape helper: worse_query (App Group) first, hotd0g fallback.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface WQAccessBridge : NSObject

+ (nullable NSString *)appGroup;
+ (int64_t)worseQueryTokenForPath:(NSString *)path;
+ (int64_t)hotdogTokenForPath:(NSString *)path;
+ (BOOL)grantPath:(NSString *)path;
+ (BOOL)grantedForPath:(NSString *)path;
+ (NSString *)statusSummary;

@end

NS_ASSUME_NONNULL_END
