// BXZManifest.h — 安装清单（记录由本工具安装的 app，支持卸载与去重）
#import <Foundation/Foundation.h>

@interface BXZManifest : NSObject
+ (NSArray<NSDictionary *> *)records;
+ (NSDictionary *)recordForBundleId:(NSString *)bundleId;
+ (NSDictionary *)recordForAppPath:(NSString *)appPath;
+ (void)recordInstalledAppPath:(NSString *)appPath
                      bundleId:(NSString *)bundleId
                       version:(NSString *)version
                   displayName:(NSString *)displayName
                     sourceIPA:(NSString *)sourceIPA;
+ (void)removeRecordForAppPath:(NSString *)appPath;
@end
