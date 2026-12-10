// BXZPaths.h — bxz IPA 管理器路径常量与工具
// 目标：iPad mini 2 / iOS 10.3.3（越狱，root 权限）
#import <Foundation/Foundation.h>

@interface BXZPaths : NSObject

/** Documents 扫描根目录（IPA 来源）。默认 /var/mobile/Documents。 */
+ (NSString *)documentsDirectory;

/** 备用扫描目录（root 用户文档）。 */
+ (NSString *)rootDocumentsDirectory;

/** 工作暂存根目录 /var/mobile/Documents/.bxz */
+ (NSString *)scratchDirectory;

/** 已安装应用扫描目录数组：/Applications 与 /var/containers/Bundle/Application */
+ (NSArray<NSString *> *)installedAppDirectories;

/** 应用数据容器根目录（仅用于精确匹配 bundle id，默认不删）。 */
+ (NSString *)dataContainersDirectory;

/** 设置持久化路径。 */
+ (NSString *)settingsPath;

/** 安装清单路径（记录本机安装的 app，便于卸载与去重）。 */
+ (NSString *)manifestPath;

/** 运行日志路径。 */
+ (NSString *)logPath;

/** 为一次安装创建独立暂存目录，返回绝对路径。 */
+ (NSString *)freshScratchSubdirectory:(NSString *)label;

/** 递归列出目录下指定扩展名的文件（不区分大小写，限制深度避免耗时）。 */
+ (NSArray<NSString *> *)filesWithExtension:(NSString *)ext inDirectory:(NSString *)dir maxDepth:(NSUInteger)depth;

/** 列出目录下的一级 .app 包路径（含指定子目录下一层）。 */
+ (NSArray<NSString *> *)appBundlesUnder:(NSString *)dir;

/** 确保目录存在（0755）。 */
+ (BOOL)ensureDirectory:(NSString *)path error:(NSError **)error;

@end
