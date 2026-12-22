// Shim.m —— 说明见 Shim.h
#import "Shim.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <objc/message.h>

static Class configClass;     // MBAssessmentModeConfiguration：一份名单
static Class assertionClass;  // MBAssessmentModeAssertion：把名单交给 macOS 的句柄

static void mb_load(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_LAZY);
        if (h == NULL) return;
        configClass = NSClassFromString(@"MBAssessmentModeConfiguration");
        assertionClass = NSClassFromString(@"MBAssessmentModeAssertion");
    });
}

BOOL mb_available(void) {
    mb_load();
    return configClass != Nil && assertionClass != Nil;
}

NSObject *mb_activate(NSArray<NSNumber *> *sys, NSArray<NSString *> *bundles, void (^done)(NSError *)) {
    if (!mb_available()) return nil;
    @try {
        SEL initSel = NSSelectorFromString(@"initWithAllowedSystemItems:allowedBundleIdentifiers:");
        SEL activateSel = NSSelectorFromString(@"activateWithConfiguration:completionHandler:");
        if (![configClass instancesRespondToSelector:initSel] || ![assertionClass instancesRespondToSelector:activateSel]) return nil;
        id (*initMsg)(id, SEL, NSArray *, NSArray *) = (void *)objc_msgSend;
        id config = initMsg([configClass alloc], initSel, sys, bundles);
        if (config == nil) return nil;
        id assertion = [[assertionClass alloc] init];
        if (assertion == nil) return nil;
        void (*activateMsg)(id, SEL, id, void (^)(NSError *)) = (void *)objc_msgSend;
        activateMsg(assertion, activateSel, config, done);
        return assertion;
    } @catch (NSException *e) {
        NSLog(@"[MenuBarIcons] mb_activate 出错：%@", e);
        return nil;
    }
}

void mb_invalidate(NSObject *handle) {
    if (handle == nil) return;
    @try {
        SEL sel = NSSelectorFromString(@"invalidate");
        if ([handle respondsToSelector:sel]) {
            void (*msg)(id, SEL) = (void *)objc_msgSend;
            msg(handle, sel);
        }
    } @catch (NSException *e) {
        NSLog(@"[MenuBarIcons] mb_invalidate 出错：%@", e);
    }
}

static void appendMethods(NSMutableString *out, Class cls, BOOL classSide) {
    unsigned int n = 0;
    Method *ms = class_copyMethodList(classSide ? object_getClass(cls) : cls, &n);
    for (unsigned int i = 0; i < n; i++) {
        [out appendFormat:@"  %@%@\n", classSide ? @"+" : @"-", NSStringFromSelector(method_getName(ms[i]))];
    }
    free(ms);
}

NSString *mb_describe(void) {
    if (!mb_available()) return @"MenuBarClientCore：找不到“菜单栏名单”接口（需要 macOS 27）\n";
    NSMutableString *out = [NSMutableString string];
    for (Class cls in @[configClass, assertionClass]) {
        [out appendFormat:@"%@\n", NSStringFromClass(cls)];
        appendMethods(out, cls, YES);
        appendMethods(out, cls, NO);
    }
    return out;
}
