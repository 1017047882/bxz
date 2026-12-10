// BXZUninstaller.h — 应用卸载器（带系统应用保护与数据容器可选清理）
#import <Foundation/Foundation.h>

@interface BXZUninstallResult : NSObject
@property (nonatomic, assign) BOOL success;
@property (nonatomic, copy) NSString *message;
- (BOOL)succeeded;
@end

@interface BXZUninstalledApp : NSObject
@property (nonatomic, copy) NSString *appPath;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, assign) BOOL systemApp;       // com.apple.* 或 /System 下：禁止卸载
@property (nonatomic, assign) BOOL installedByBxz;
@end

@interface BXZUninstaller : NSObject

/** 枚举设备上已安装应用（/Applications + /var/containers/Bundle/Application）。 */
+ (NSArray<BXZUninstalledApp *> *)listInstalledApps;

/**
 * 卸载应用：删除 .app → uicache -a → 可选 respring。
 * 数据容器默认不删（BXZSettings.deleteDataOnUninstall == NO）。
 */
+ (BXZUninstallResult *)uninstallApp:(BXZUninstalledApp *)app error:(NSError **)error;

/**
 * 带进度回调的卸载。progress 在后台执行期间回调各阶段文字；
 * respring=NO 时不重启桌面（由 UI 层在展示结果后再决定，避免 App 被秒杀看不到反馈）。
 */
+ (BXZUninstallResult *)uninstallApp:(BXZUninstalledApp *)app
                            progress:(void (^)(NSString *line))progress
                             respring:(BOOL)respring
                               error:(NSError **)error;

@end
