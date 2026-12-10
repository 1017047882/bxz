// BXZSettings.h — 用户设置（持久化到 .bxz/settings.plist）
#import <Foundation/Foundation.h>

@interface BXZSettings : NSObject
@property (nonatomic, assign) BOOL autoScanEnabled;
@property (nonatomic, assign) NSTimeInterval autoScanInterval;   // 秒
@property (nonatomic, assign) BOOL respringAfterInstall;
@property (nonatomic, assign) BOOL deleteDataOnUninstall;        // 危险：默认 NO
@property (nonatomic, assign) BOOL includeRootDocuments;        // 是否扫描 /var/root/Documents
@property (nonatomic, copy) NSString *ldidPath;
@property (nonatomic, copy) NSString *uicachePath;

+ (instancetype)sharedSettings;
- (void)load;
- (void)save;
- (NSArray<NSString *> *)scanDirectories;
@end
