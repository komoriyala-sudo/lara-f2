//
//  ZSignBridge.mm
//  Endorphin
//

#import "ZSignBridge.h"
#include "zsign_shim.h"

@implementation ZSignBridge

+ (NSString *)signIPA:(NSString *)inputPath
           outputPath:(NSString *)outputPath
              p12Path:(NSString *)p12Path
             password:(NSString *)password
        provisionPath:(NSString *)provisionPath
             bundleId:(NSString *)bundleId
        bundleVersion:(NSString *)bundleVersion
          displayName:(NSString *)displayName
          removeWatch:(BOOL)removeWatch
{
    char *err = NULL;
    const char *bid = bundleId.length ? bundleId.UTF8String : NULL;
    const char *bver = bundleVersion.length ? bundleVersion.UTF8String : NULL;
    const char *dname = displayName.length ? displayName.UTF8String : NULL;
    int ok = zs_sign_ipa(inputPath.fileSystemRepresentation,
                         outputPath.fileSystemRepresentation,
                         NSTemporaryDirectory().fileSystemRepresentation,
                         p12Path.fileSystemRepresentation,
                         (password ?: @"").UTF8String,
                         provisionPath.fileSystemRepresentation,
                         NULL,
                         bid,
                         bver,
                         dname,
                         removeWatch ? 1 : 0,
                         &err);
    if (ok) return nil;
    NSString *message = err ? [NSString stringWithUTF8String:err] : @"签名失败";
    if (err) zs_free(err);
    return message ?: @"签名失败";
}

@end
