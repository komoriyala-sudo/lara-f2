//
//  TCInjector.m
//  Endorphin
//

#import "TCInjector.h"
#import "TCVirtualFS.h"
#import "TCDeb.h"
#import "../cyanide_home/CHRemote.h"

@implementation TCInjector

+ (instancetype)shared {
    static TCInjector *injector;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ injector = [TCInjector new]; });
    return injector;
}

- (void)syncShims {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *src = [NSBundle.mainBundle.resourcePath
        stringByAppendingPathComponent:@"TweakCoreShims"];
    NSString *dst = [TCVirtualFS.shared.rootPath
        stringByAppendingPathComponent:@"Shims"];
    if (![fm fileExistsAtPath:src]) return;
    [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *name in @[@"TweakCorePathShim.dylib",
                             @"TweakCoreCompat.dylib",
                             @"TweakCoreHook.dylib"]) {
        NSString *s = [src stringByAppendingPathComponent:name];
        NSString *d = [dst stringByAppendingPathComponent:name];
        if (![fm fileExistsAtPath:s]) continue;
        [fm removeItemAtPath:d error:nil];
        [fm copyItemAtPath:s toPath:d error:nil];
    }
}

- (BOOL)remoteDlopen:(NSString *)path log:(void (^ _Nullable)(NSString *line))logBlock {
    if (!path.length) return NO;
    uint64_t remote = r_alloc_str(path.UTF8String);
    if (!remote) {
        if (logBlock) logBlock([NSString stringWithFormat:@"remote malloc failed: %@",
            path.lastPathComponent]);
        return NO;
    }
    // RTLD_NOW = 2
    uint64_t handle = r_dlsym_call(R_TIMEOUT, "dlopen", remote, 2, 0, 0, 0, 0, 0, 0);
    r_free(remote);
    if (logBlock) logBlock([NSString stringWithFormat:@"dlopen %@ -> 0x%llx",
        path.lastPathComponent, handle]);
    return handle != 0;
}

- (NSString *)injectSpringBoard:(void (^ _Nullable)(NSString *line))logBlock {
    [self syncShims];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = TCVirtualFS.shared.rootPath;
    NSString *shims = [root stringByAppendingPathComponent:@"Shims"];

    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    for (NSString *name in @[@"TweakCorePathShim.dylib",
                             @"TweakCoreCompat.dylib",
                             @"TweakCoreHook.dylib"]) {
        NSString *p = [shims stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:p]) [paths addObject:p];
    }
    for (NSDictionary *entry in TCDeb.shared.registeredTweaks) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        if (![entry[@"enabled"] boolValue]) continue;
        NSString *dylib = entry[@"path"];
        if ([dylib isKindOfClass:NSString.class] && [fm fileExistsAtPath:dylib]) {
            [paths addObject:dylib];
        }
    }
    if (paths.count == 0) {
        return @"没有可注入的 dylib（先安装 deb，或检查 app 里的 TweakCoreShims 是否编出来了）";
    }
    int ok = 0;
    for (NSString *p in paths) {
        if ([self remoteDlopen:p log:logBlock]) ok++;
    }
    return [NSString stringWithFormat:@"已注入 %d/%lu 个 dylib 到 SpringBoard",
        ok, (unsigned long)paths.count];
}

@end
