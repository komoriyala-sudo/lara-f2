//
//  TCInjector.h
//  Endorphin
//
//  Injects the TweakCore shims + registered tweak dylibs into SpringBoard
//  using lara's RemoteCall session. Ported from nyushagn12/Hvrizxn (GPL-3.0),
//  reimplemented on top of lara's CHRemote (r_alloc_str / r_dlsym_call).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TCInjector : NSObject

+ (instancetype)shared;

/// Copy the shim dylibs bundled in the app (TweakCoreShims/) to <root>/Shims.
- (void)syncShims;

/// dlopen the shims + every enabled registered tweak in the current
/// RemoteCall target (SpringBoard). Requires mgr.rcready.
- (NSString *)injectSpringBoard:(void (^ _Nullable)(NSString *line))logBlock;

@end

NS_ASSUME_NONNULL_END
