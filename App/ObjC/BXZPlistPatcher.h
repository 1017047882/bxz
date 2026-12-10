// BXZPlistPatcher.h — 安装前补全 Info.plist 平台键（缺键会被 lsd 拒绝）
#import <Foundation/Foundation.h>

@interface BXZPlistPatcher : NSObject

/**
 * 补全 .app/Info.plist 的 iOS 安装必需平台键：
 *   CFBundleSupportedPlatforms = [iPhoneOS]
 *   DTPlatformName = iphoneos
 *   UIDeviceFamily = [1,2]（iPad 需要 2）
 *   DTSDKName / CFBundleInfoDictionaryVersion 兜底
 * 就地写回，失败返回 NO。
 */
+ (BOOL)patchAppBundle:(NSString *)appBundlePath error:(NSError **)error;

/** 读取 app 的 Info.plist（不存在返回 nil）。 */
+ (NSDictionary *)infoPlistForApp:(NSString *)appBundlePath;

@end
