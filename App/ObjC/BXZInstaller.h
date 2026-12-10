// BXZInstaller.h — IPA 安装器（解包 → 补 plist → 落盘 → 伪签名 → 注册 → respring）
#import <Foundation/Foundation.h>

@interface BXZInstallResult : NSObject
@property (nonatomic, assign) BOOL success;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, copy) NSString *installedAppPath;
@property (nonatomic, copy) NSString *logText;
- (BOOL)succeeded;
@end

@interface BXZInstaller : NSObject

/**
 * 安装 IPA。流程严格对齐 mini 真机免签通道：
 *  1) libarchive 解压到暂存目录
 *  2) 补全 Info.plist 平台键（lsd 要求）
 *  3) 拷贝 .app 到 /Applications/<Name>.app，chown root:wheel + 755
 *  4) ldid -S 伪签名主二进制（以及内嵌 Mach-O）
 *  5) uicache -a 注册图标
 *  6) 可选 killall SpringBoard 立即生效
 */
+ (BXZInstallResult *)installIPAAtPath:(NSString *)ipaPath progress:(void (^)(NSString *))progress error:(NSError **)error;

@end
