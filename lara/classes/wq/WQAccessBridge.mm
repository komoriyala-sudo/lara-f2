//
//  WQAccessBridge.mm
//  Endorphin
//

#import "WQAccessBridge.h"
#import <Security/Security.h>
#if __has_include(<Security/SecTask.h>)
#import <Security/SecTask.h>
#else
#ifdef __cplusplus
extern "C" {
#endif
typedef struct __SecTask *SecTaskRef;
SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);
#ifdef __cplusplus
}
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif
int64_t worse_query(NSString *path, NSString *group, bool alt_flags, bool create_dir);
int64_t wq_hotdog_token(NSString *path);
#ifdef __cplusplus
}
#endif

static NSMutableDictionary<NSString *, NSNumber *> *gHandles;
static NSObject *gLock;

static void wqbridge_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gHandles = [NSMutableDictionary dictionary];
        gLock = [NSObject new];
    });
}

static NSString *wqbridge_group(void) {
    SecTaskRef task = SecTaskCreateFromSelf(NULL);
    if (!task) return nil;
    CFTypeRef val = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.security.application-groups"), NULL);
    CFRelease(task);
    if (!val) return nil;
    if (CFGetTypeID(val) != CFArrayGetTypeID()) {
        CFRelease(val);
        return nil;
    }
    NSArray *arr = (__bridge NSArray *)val;
    NSString *first = arr.firstObject;
    CFRelease(val);
    return [first isKindOfClass:NSString.class] ? first : nil;
}

static NSString *wqbridge_normalize(NSString *path) {
    if ([path hasPrefix:@"/var/"]) {
        return [@"/private" stringByAppendingString:path];
    }
    return path;
}

@implementation WQAccessBridge

+ (NSString *)appGroup {
    return wqbridge_group();
}

+ (int64_t)worseQueryTokenForPath:(NSString *)path {
    NSString *group = wqbridge_group();
    if (!group.length) return -1;
    BOOL alt = (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26) &&
               [path containsString:@"/var/mobile/Containers/Shared/AppGroup"];
    return worse_query(wqbridge_normalize(path), group, alt, false);
}

+ (int64_t)hotdogTokenForPath:(NSString *)path {
    NSString *p = wqbridge_normalize(path);
    if (![p hasPrefix:@"/private/var/"]) return -1;
    return wq_hotdog_token(p);
}

+ (BOOL)grantPath:(NSString *)path {
    wqbridge_init();
    if (!path.length) return NO;
    NSString *norm = wqbridge_normalize(path);
    @synchronized (gLock) {
        if (gHandles[norm]) return YES;
        int64_t handle = [self worseQueryTokenForPath:norm];
        if (handle < 0) handle = [self hotdogTokenForPath:norm];
        if (handle >= 0) {
            gHandles[norm] = @(handle);
            return YES;
        }
    }
    return NO;
}

+ (BOOL)grantedForPath:(NSString *)path {
    wqbridge_init();
    NSString *norm = wqbridge_normalize(path);
    @synchronized (gLock) {
        return gHandles[norm] != nil;
    }
}

+ (NSString *)statusSummary {
    NSString *group = wqbridge_group();
    if (!group.length) {
        return @"worse_query: 无 App Group（需带 App Group 的描述文件）";
    }
    return [NSString stringWithFormat:@"worse_query App Group: %@", group];
}

@end
