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

/// Validates a p12 + mobileprovision pair using zsign's OpenSSL implementation
/// (iOS SecPKCS12Import rejects many OpenSSL 3 generated p12 files with
/// errSecDecode -26275). Returns nil on success, or a localized error message.
/// On success, outCN / outTeamId / outAppId are filled when non-NULL.
+ (nullable NSString *)inspectCertificate:(NSString *)p12Path
                                 password:(NSString *)password
                            provisionPath:(NSString *)provisionPath
                                      cn:(NSString * _Nullable * _Nullable)outCN
                                  teamId:(NSString * _Nullable * _Nullable)outTeamId
                                   appId:(NSString * _Nullable * _Nullable)outAppId;

@end

NS_ASSUME_NONNULL_END
