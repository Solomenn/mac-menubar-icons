// Shim.h
// 连接 macOS 27 的私有框架 MenuBarClientCore 里的“菜单栏名单”接口。
// 接口是运行时才去找的（dlopen + NSClassFromString），找不到时 mb_available 返回 NO，程序什么都不藏。
// 这套接口的用法参考了开源项目 Dimble（github.com/fif7y/dimble，GPL-3.0）里的 MBAssessmentShim.m。

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 这台 Mac 上找不找得到“菜单栏名单”接口：找得到返回 YES（macOS 27），找不到返回 NO。
BOOL mb_available(void);

/// 把名单交给 macOS：sys 是要显示的系统图标编号（0 电池、1 蓝牙、2 时钟、3 显示器、4 输入法、5 声音、6 Wi-Fi、7 屏幕镜像、8 控制中心），
/// bundles 是要显示图标的程序的 bundle id。名单之外的图标由 macOS 藏起来。
/// 返回这份名单的句柄（要一直留着，丢掉或程序退出时 macOS 把图标全部放回来），接口找不到时返回 nil。
/// done 在 macOS 处理完后调用：成功时参数是 nil，失败时是错误。
NSObject * _Nullable mb_activate(NSArray<NSNumber *> *sys, NSArray<NSString *> *bundles, void (^done)(NSError * _Nullable error));

/// 收回一份名单：这份名单藏起来的图标全部放回来。
void mb_invalidate(NSObject * _Nullable handle);

/// 诊断用：列出这两个私有类有哪些方法，接口找不到时说明找不到。
NSString *mb_describe(void);

NS_ASSUME_NONNULL_END
