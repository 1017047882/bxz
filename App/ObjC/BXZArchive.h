// BXZArchive.h — IPA(ZIP) 读取与解压（自包含实现，仅依赖系统 zlib）
// 背景：iOS 10.3 的 libarchive.2.dylib 导出符号与 Xcode 16 SDK 的 libarchive.tbd
// 不一致（真机 DYLD: Symbol not found: _archive_read_support_filter_all），
// 故改为自解析 ZIP 中央目录 + zlib raw-inflate；libz 在 iOS 10 上 ABI 稳定。
#import <Foundation/Foundation.h>

@interface BXZArchive : NSObject

/** 从 IPA 中读取 Payload/*.app/Info.plist（不落地解压）。找不到返回 nil。 */
+ (NSDictionary *)infoPlistFromIPA:(NSString *)ipaPath error:(NSError **)error;

/** 将 IPA 解压到目标目录（只解 Payload 下文件，带路径穿越防护）。 */
+ (BOOL)extractIPA:(NSString *)ipaPath toDirectory:(NSString *)dest error:(NSError **)error;

@end
