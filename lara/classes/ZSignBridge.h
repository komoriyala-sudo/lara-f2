//
//  ZSignBridge.h
//  Endorphin
//
//  Thin ObjC wrapper around the zsign C shim.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ZSignBridge : NSObject

/// Returns nil on success, or a localized error message on failure.
+ (nullable NSString *)signIPA:(NSString *)inputPath
                    outputPath:(NSString *)outputPath
                       p12Path:(NSString *)p12Path
                      password:(NSString *)password
                 provisionPath:(NSString *)provisionPath
                      bundleId:(nullable NSString *)bundleId
                 bundleVersion:(nullable NSString *)bundleVersion
                   displayName:(nullable NSString *)displayName
                   removeWatch:(BOOL)removeWatch;

@end

NS_ASSUME_NONNULL_END
