// 测试用：假的 MenuBarClientCore。GitHub 的 macOS 26 机器上没有“菜单栏名单”接口，用它顶替，
//   MenuBarIcons 每交一次名单，就往环境变量 FAKE_MENUBAR_OUT 指向的文件里追加一行：名单里的程序，用逗号隔开。
#import <Foundation/Foundation.h>

@interface MBAssessmentModeConfiguration : NSObject
@property (copy) NSArray<NSString *> *bundles;
@end
@implementation MBAssessmentModeConfiguration
- (instancetype)initWithAllowedSystemItems:(NSArray *)items allowedBundleIdentifiers:(NSArray *)bundles {
    if ((self = [super init])) _bundles = [bundles copy];
    return self;
}
@end

@interface MBAssessmentModeAssertion : NSObject
@end
@implementation MBAssessmentModeAssertion
- (void)activateWithConfiguration:(MBAssessmentModeConfiguration *)c completionHandler:(void (^)(NSError *))done {
    FILE *f = fopen(getenv("FAKE_MENUBAR_OUT"), "a");
    if (f) { fprintf(f, "%s\n", [c.bundles componentsJoinedByString:@","].UTF8String); fclose(f); }
    done(nil);
}
- (void)invalidate {}
@end
